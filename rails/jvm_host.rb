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
      args = ['-O2', "-I#{@dir}", "-I#{__dir__}", "-I#{@jdk}/include", "-I#{@jdk}/include/#{arch}", File.join(__dir__, 'jvm.c')]
      args << File.join(@dir, 'service.a') unless @methods.empty?
      exec(*Shellwords.split(ENV.fetch('CC', 'cc')), *args, "-L#{lib}", "-Wl,-rpath,#{lib}", '-ljvm', '-lm', '-lpthread', '-ldl', '-o', output)
    end

    private

    # Keep the loop on the Java side; Ruby calls Java once, and Java calls JNI
    # once. Do not coerce strings, floats, truthy objects or oversized integers.
    def java_batch(method, i)
      params = method.fetch('params')
      width = params.size
      fields = params.map.with_index do |type, j|
        "        words[done * #{width} + #{j}] = read_#{type}(context, row.entry(#{j}));"
      end
      result = method['result'] == 'bool' ? 'asBoolean(context, value != 0)' : 'asFixnum(context, value)'
      <<~JAVA
        private static native long b#{i}(long[] words, int count, boolean timed);
        public static RubyArray<?> batch#{i}(RubyArray<?> rows, boolean timed) {
          ThreadContext context = rows.getRuntime().getCurrentContext();
          int count = rows.getLength();
          if (count > Integer.MAX_VALUE / #{width + 1}) throw rangeError(context, "batch too large");
          long start = timed ? System.nanoTime() : 0;
          long[] words = new long[count * #{width + 1}];
          int done = 0;
          try {
            for (; done < count; ++done) {
              if (!(rows.entry(done) instanceof RubyArray<?> row)) throw typeError(context, "expected Array row");
              if (row.getLength() != #{width}) throw argumentError(context, "expected #{width} arguments in row " + done);
        #{fields.join("\n")}
            }
          } catch (RaiseException failure) {
            // An earlier trap takes precedence over a later conversion error.
            if (done > 0) b#{i}(words, done, false);
            throw failure;
          }
          long nativeNs = count == 0 ? 0 : b#{i}(words, count, timed);
          IRubyObject[] results = new IRubyObject[count];
          for (int j = 0; j < count; ++j) {
            long value = words[count * #{width} + j];
            results[j] = #{result};
          }
          RubyArray<?> out = newArrayNoCopy(context, results);
          if (!timed) return out;
          long conversion = System.nanoTime() - start - nativeNs;
          return newArray(context, out, asFixnum(context, conversion), asFixnum(context, nativeNs));
        }
      JAVA
    end

    def java_source
      declarations = @methods.map.with_index do |method, i|
        params = method['params'].map.with_index { |type, j| "#{JAVA.fetch(type)} a#{j}" }
        code = +"public static native #{JAVA.fetch(method['result'])} n#{i}(#{params.join(', ')});\n"
        code << java_batch(method, i) if method['batch']
        code
      end
      <<~JAVA
        package hgb;
        import java.nio.charset.StandardCharsets;
        import org.jruby.*;
        import org.jruby.exceptions.RaiseException;
        import org.jruby.runtime.ThreadContext;
        import org.jruby.runtime.builtin.IRubyObject;
        import static org.jruby.api.Convert.*;
        import static org.jruby.api.Create.*;
        import static org.jruby.api.Error.*;
        public final class Bridge {
          private static long read_i64(ThreadContext context, IRubyObject arg) {
            if (arg instanceof RubyFixnum n) return n.getValue();
            if (arg instanceof RubyBignum n) {
              if (n.getValue().bitLength() > 63) throw rangeError(context, "outside signed 64-bit range");
              return n.getValue().longValue();
            }
            throw typeError(context, "expected Integer");
          }
          private static long read_bool(ThreadContext context, IRubyObject arg) {
            if (!(arg instanceof RubyBoolean)) throw typeError(context, "expected bool");
            return arg.isTrue() ? 1 : 0;
          }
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
      { 'Batch' => false, 'BatchTiming' => true }.each do |mod, timed|
        body << "  module #{mod}\n"
        @methods.each_with_index do |method, i|
          next unless method['batch']
          body << <<~RUBY
            def self.#{method['name']}(rows)
              raise TypeError, 'expected Array' unless Array === rows
              Java::Hgb::Bridge.batch#{i}(rows, #{timed})
            end
          RUBY
        end
        body << "  end\n"
      end
      body << "end\n"
    end

    def jni_batch(method, i)
      width = method['params'].length
      <<~C
        static jlong JNICALL b#{i}(JNIEnv *env, jclass cls, jlongArray data, jint count, jboolean timed) {
          if (!data || count <= 0 || count > (*env)->GetArrayLength(env, data) / #{width + 1}) {
            jclass error = (*env)->FindClass(env, "java/lang/IllegalArgumentException");
            if (error) (*env)->ThrowNew(env, error, "invalid batch size");
            return 0;
          }
          jlong *words = (*env)->GetLongArrayElements(env, data, NULL);
          if (!words) return 0;
          uint64_t elapsed = run_batch(hgbrows_#{method['name']}, (int64_t *)words, count, #{width}, timed);
          int trap = blood_last_trap_code();
          (*env)->ReleaseLongArrayElements(env, data, words, trap ? JNI_ABORT : 0);
          if (trap) {
            jclass error = (*env)->FindClass(env, "java/lang/ArithmeticException");
            if (error) (*env)->ThrowNew(env, error, blood_last_trap_msg());
            return 0;
          }
          return (jlong)elapsed;
        }
      C
    end

    def registration
      return 'static int register_methods(JNIEnv *env, jclass cls) { return 1; }' if @methods.empty?
      code = +"#include \"service.h\"\n#include \"batch.h\"\n"
      entries = []
      @methods.each_with_index do |method, i|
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
        entries << %Q[{"n#{i}", "#{signature}", (void *)n#{i}}]
        next unless method['batch']
        code << jni_batch(method, i)
        entries << %Q!{"b#{i}", "([JIZ)J", (void *)b#{i}}!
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
