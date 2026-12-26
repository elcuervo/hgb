# frozen_string_literal: true

module Hgb
  # Compile the service into the host itself. The JVM calls these symbols via
  # RegisterNatives; neither a Ruby C extension nor a companion jar is needed.
  class JvmHost
    JAVA = { 'i64' => 'long', 'bool' => 'boolean' }.freeze
    DESCRIPTOR = { 'i64' => 'J', 'bool' => 'Z' }.freeze

    def initialize(dir, methods)
      @dir = dir
      @methods = methods
      @jdk = Java::JavaLang::System.get_property('java.home')
      @jruby = RbConfig::CONFIG.fetch('prefix')
      @jar = File.join(@jruby, 'lib/jruby.jar')
    end

    def link(output, root, startup)
      abort "hgb rails: expected a JRuby distribution at #{@jruby}" unless File.file?(@jar)
      source = File.join(@dir, 'Bridge.java')
      File.write(source, java_source)
      system(File.join(@jdk, 'bin/javac'), '-cp', @jar, '-d', @dir, source, exception: true)
      bridge = File.binread(File.join(@dir, 'hgb/Bridge.class'))
      File.write(File.join(@dir, 'app.h'), header(root, ruby_bindings + startup, bridge))
      arch = Java::JavaLang::System.get_property('os.name') == 'Mac OS X' ? 'darwin' : 'linux'
      lib = File.join(@jdk, 'lib/server')
      args = ["-I#{@dir}", "-I#{@jdk}/include", "-I#{@jdk}/include/#{arch}", File.join(__dir__, 'jvm.c')]
      args << File.join(@dir, 'service.a') unless @methods.empty?
      exec(*Shellwords.split(ENV.fetch('CC', 'cc')), *args, "-L#{lib}", "-Wl,-rpath,#{lib}", '-ljvm', '-lm', '-lpthread', '-ldl', '-o', output)
    end

    private

    def java_source
      declarations = @methods.map.with_index do |method, i|
        params = method['params'].map.with_index { |type, j| "#{JAVA.fetch(type)} a#{j}" }
        "public static native #{JAVA.fetch(method['result'])} n#{i}(#{params.join(', ')});"
      end
      <<~JAVA
        package hgb;
        import java.nio.charset.StandardCharsets;
        public final class Bridge {
          #{declarations.join("\n  ")}
          public static void run(byte[][] bytes) {
            String[] args = new String[bytes.length];
            for (int i = 0; i < args.length; i++) args[i] = new String(bytes[i], StandardCharsets.UTF_8);
            org.jruby.main.Main.main(args);
          }
        }
      JAVA
    end

    def ruby_bindings
      return '' if @methods.empty?
      body = +"module HgbNative\n"
      @methods.each_with_index do |method, i|
        args = method['params'].each_index.map { |j| "a#{j}" }.join(', ')
        body << "  def #{method['name']}(#{args})\n"
        method['params'].each_with_index do |type, j|
          if type == 'i64'
            body << "    raise TypeError, 'expected Integer' unless Integer === a#{j}\n"
            body << "    raise RangeError, 'outside signed 64-bit range' unless a#{j}.between?(-9223372036854775808, 9223372036854775807)\n"
          else
            body << "    raise TypeError, 'expected bool' unless true.equal?(a#{j}) || false.equal?(a#{j})\n"
          end
        end
        body << "    Java::Hgb::Bridge.n#{i}(#{args})\n  end\n"
      end
      body << "end\n"
    end

    def registration
      return 'static int register_methods(JNIEnv *env, jclass cls) { return 1; }' if @methods.empty?
      code = +"#include \"service.h\"\n"
      entries = @methods.map.with_index do |method, i|
        params = method.fetch('params')
        names = params.each_index.map { |j| "a#{j}" }
        arguments = params.map.with_index { |type, j| ", j#{JAVA.fetch(type)} #{names[j]}" }.join
        result = JAVA.fetch(method.fetch('result'))
        code << <<~C
          static j#{result} JNICALL n#{i}(JNIEnv *env, jclass cls#{arguments}) {
            j#{result} value = hgb_#{method['name']}(#{names.join(', ')});
            if (blood_last_trap_code()) {
              jclass error = (*env)->FindClass(env, "java/lang/ArithmeticException");
              if (error) (*env)->ThrowNew(env, error, blood_last_trap_msg());
              return 0;
            }
            return value;
          }
        C
        signature = "(#{params.map { |type| DESCRIPTOR.fetch(type) }.join})#{DESCRIPTOR.fetch(method['result'])}"
        %Q[{"n#{i}", "#{signature}", (void *)n#{i}}]
      end
      code << <<~C
        static int register_methods(JNIEnv *env, jclass cls) {
          JNINativeMethod methods[] = {#{entries.join(',')}};
          return (*env)->RegisterNatives(env, cls, methods, #{entries.size}) == JNI_OK;
        }
      C
    end

    def header(root, startup, bridge)
      options = ["-Djava.class.path=#{@jar}", "-Djruby.home=#{@jruby}", "-Djruby.lib=#{@jruby}/lib",
                 "-Djffi.boot.library.path=#{@jruby}/lib/jni", '-Xss2m', '--enable-native-access=ALL-UNNAMED']
      %w[java.base/java.io java.base/java.nio.channels java.base/sun.nio.ch java.management/sun.management].each do |pkg|
        options << "--add-opens=#{pkg}=ALL-UNNAMED"
      end
      <<~C
        static char root[] = {#{root.bytes.join(',')},0};
        static char startup[] = {#{startup.bytes.join(',')},0};
        static unsigned char bridge_class[] = {#{bridge.bytes.join(',')}};
        static JavaVMOption options[] = {#{options.map { |option| "{(char[]){#{option.bytes.join(',')},0},NULL}" }.join(',')}};
        #{registration}
      C
    end
  end
end
