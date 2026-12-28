# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-render') do |dir|
  file = File.join(dir, 'render.rb')
  exe = File.join(dir, 'render')
  File.write(file, <<~'RUBY')
    WIDTH = Integer(ARGV[0] || 3)
    HEIGHT = WIDTH
    COUNT = ARGV.length
    ENABLED = true
    LABELS = ['red', 'blue']
    SAMPLES = (1..HEIGHT).map { |i| i * WIDTH }
    PIXELS = SAMPLES
    class Wheel
      MASK = 0xF_f
      REMAINDER = WIDTH + 1
      def initialize(seed)
        print 'init '
        @a = seed
        @b, @c = 0x80, 0xFF
      end
      def a; @a; end
      def a=(value)
        @a = value & MASK
        false
      end
      def rotate
        @a, @b, @c = @b, @c, @a
        @a
      end
      def ready?
        ENABLED and @a >= 0 and REMAINDER > 1
      end
      def distance(other)
        @a - other.a
      end
    end
    printf('start%% ')
    WHEEL = Wheel.new(HEIGHT)
    ALIAS = WHEEL
    def scan
      printf("%s %d %i %d\n", LABELS[1], WIDTH, HEIGHT, COUNT)
      if ALIAS.ready? and HEIGHT > 0
        PIXELS[0] = WHEEL.rotate
        print SAMPLES[0].chr
        print ALIAS.rotate.chr
        print WHEEL.rotate.chr
      end
      value = ALIAS.a = WIDTH + 257
      p value, WHEEL.a
      p (true or false and false), (false and WHEEL.rotate == 0)
      p ALIAS.a
    end
    scan
    scan
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, file, '--passes', passes, '-o', exe)
    raise "#{passes}: #{out}" unless status.success?
    [[], ['0x5']].each do |args|
      expected, ruby = Open3.capture2e('ruby', '--disable-gems', file, *args, binmode: true)
      actual, native = Open3.capture2e(exe, *args, binmode: true)
      raise "#{passes} #{args}: #{actual.inspect} != #{expected.inspect}" unless ruby.success? && native.success? && actual == expected
    end
  end

  ['puts 0x', 'puts 0x1__a', 'puts 0x8000000000000000', 'printf("%d")',
   'class X; def a=(x, y); x; end; end', 'N = ARGV.length; N = 1'].each do |bad|
    File.write(file, bad)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "expected rejection for #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end
end
