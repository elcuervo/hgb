# frozen_string_literal: true

# Build-time tooling runs with the application's Ruby, not the compiler's Ruby.
# No application code runs until the resulting executable is started.
require 'rbconfig'
require 'json'
require 'shellwords'
require 'digest/sha2'
require_relative 'jvm_host' if RUBY_ENGINE == 'jruby'

module Hgb
  class Host
    def initialize(dir)
      @dir = dir
    end

    def prepare(path, service)
      root = File.realpath(path)
      %w[bin/rails config/boot.rb config/environment.rb].each do |file|
        abort "hgb rails: missing #{root}/#{file}" unless File.file?(File.join(root, file))
      end
      config = { root: root }
      unless service.empty?
        file = File.realpath(File.expand_path(service, root))
        source = File.binread(file).force_encoding(Encoding::UTF_8)
        config.merge!(file: file, digest: Digest::SHA256.hexdigest(source))
        print source
      end
      File.write(File.join(@dir, 'app.json'), JSON.generate(config))
    end

    def link(output)
      app = JSON.parse(File.read(File.join(@dir, 'app.json')))
      native = app.key?('file')
      app['owner'] = File.read(File.join(@dir, 'owner')) if native
      methods = native ? JSON.parse(File.read(File.join(@dir, 'native.json'))) : []
      if RUBY_ENGINE == 'jruby'
        return JvmHost.new(@dir, methods).link(output, app.fetch('root'), startup(app))
      end
      config = RbConfig::CONFIG
      abort 'hgb rails: the application Ruby needs a shared libruby' unless config['ENABLE_SHARED'] == 'yes'
      source = File.join(@dir, 'host.c')
      File.write(source, host(app, methods))
      flags = ["-I#{config.fetch('rubyhdrdir')}", "-I#{config.fetch('rubyarchhdrdir')}", source]
      flags << File.join(@dir, 'service.a') if native
      libdir = config.fetch('libdir')
      flags.concat(["-L#{libdir}", "-Wl,-rpath,#{libdir}"])
      flags.concat(Shellwords.split(config.fetch('LIBRUBYARG_SHARED')))
      flags.concat(Shellwords.split(config.fetch('MAINLIBS')) | Shellwords.split(config.fetch('LIBS')))
      exec(*Shellwords.split(ENV.fetch('CC', config.fetch('CC'))), *flags, '-o', output)
    end

    private

    def binding_code(method)
      name, params, result = method.values_at('name', 'params', 'result')
      abort "hgb rails: #{name} has more than 15 parameters" if params.length > 15
      arguments = params.each_index.map { |i| ", VALUE arg#{i}" }.join
      values = params.each_with_index.map { |type, i| "  #{type == 'i64' ? 'int64_t' : 'bool'} a#{i} = as_#{type}(arg#{i});" }
      call = "hgb_#{name}(#{params.each_index.map { |i| "a#{i}" }.join(', ')})"
      <<~C
        static VALUE invoke_#{name}(VALUE self#{arguments}) {
        #{values.join("\n")}
          #{result == 'i64' ? 'int64_t' : 'bool'} value = #{call};
          if (blood_last_trap_code()) rb_raise(rb_eRuntimeError, "Blood trap in #{name}: %s", blood_last_trap_msg());
          return #{result == 'i64' ? 'LL2NUM(value)' : '(value ? Qtrue : Qfalse)'};
        }
      C
    end

    def bindings(methods)
      return '' if methods.empty?
      <<~C
        #include "service.h"
        static int64_t as_i64(VALUE arg) {
          if (!RB_INTEGER_TYPE_P(arg)) rb_raise(rb_eTypeError, "expected Integer");
          return NUM2LL(arg);
        }
        static bool as_bool(VALUE arg) {
          if (arg != Qtrue && arg != Qfalse) rb_raise(rb_eTypeError, "expected bool");
          return arg == Qtrue;
        }
        #{methods.map { |method| binding_code(method) }.join}
        static void bind_native(void) {
          VALUE mod = rb_define_module("HgbNative");
          #{methods.map { |m| %Q{rb_define_method(mod, "#{m['name']}", invoke_#{m['name']}, #{m['params'].length});} }.join("\n  ")}
        }
      C
    end

    def startup(app)
      code = +"$0 = File.expand_path('bin/rails')\n"
      if app.key?('file')
        code << <<~RUBY
          require './config/boot'
          require 'rails'
          require 'digest/sha2'
          class HgbRailtie < Rails::Railtie
            config.to_prepare do
              file = #{app.fetch('file').dump}
              raise 'hgb: native source changed; rebuild the host' unless Digest::SHA256.file(file).hexdigest == #{app.fetch('digest').dump}
              owner = Object.const_get(#{app.fetch('owner').dump}, false)
              next if owner.singleton_class.ancestors.include?(HgbNative)
              HgbNative.instance_methods(false).each do |name|
                method = owner.public_method(name)
                path = method.source_location&.first
                raise "hgb: unexpected implementation of \#{name}" unless path && File.identical?(file, path) && method.owner == owner.singleton_class
              end
              owner.singleton_class.prepend(HgbNative)
            end
          end
        RUBY
      end
      code << <<~'RUBY'
        if ARGV.empty?
          require './config/environment'
          abort 'Rails did not initialize' unless Rails.application.initialized?
          engine = RUBY_ENGINE == 'jruby' ? "JRuby #{JRUBY_VERSION}" : "CRuby #{RUBY_VERSION}"
          puts "#{Rails.application.class.name} initialized (Rails #{Rails.version}, embedded #{engine})"
        else
          load $0
        end
      RUBY
    end

    # Emit byte literals rather than interpolating paths or Ruby into C syntax.
    def bytes(value)
      "{#{value.bytes.join(',')},0}"
    end

    def host(app, methods)
      <<~C
        #include <ruby.h>
        #include <locale.h>
        #include <unistd.h>
        #include <stdio.h>
        #include <stdlib.h>
        #{bindings(methods)}
        static char root[] = #{bytes(app.fetch('root'))};
        static char startup[] = #{bytes(startup(app))};
        int main(int argc, char **argv) {
          if (chdir(root) != 0) { perror(root); return 1; }
          setlocale(LC_CTYPE, "");
          ruby_sysinit(&argc, &argv);
          RUBY_INIT_STACK;
          ruby_init();
          #{'bind_native();' unless methods.empty?}
          char **args = calloc((size_t)argc + 4, sizeof(char *));
          if (!args) return 1;
          args[0] = argv[0]; args[1] = "-e"; args[2] = startup; args[3] = "--";
          for (int i = 1; i < argc; ++i) args[i + 3] = argv[i];
          return ruby_run_node(ruby_options(argc + 3, args));
        }
      C
    end
  end
end

begin
  mode, dir, path, service, runtime = ARGV
  expected = runtime == 'cruby' ? 'ruby' : 'jruby'
  abort "hgb rails: expected #{runtime}, got #{RUBY_ENGINE}" unless RUBY_ENGINE == expected
  host = Hgb::Host.new(dir)
  mode == 'prepare' ? host.prepare(path, service) : host.link(path)
rescue SystemCallError => e
  abort "hgb rails: #{e.message}"
end
