# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-objects') do |dir|
  file = File.join(dir, 'objects.rb')
  File.write(file, <<~'RUBY')
    class SampleData
      attr_accessor :b
      def initialize(n)
        @b = n
      end
      def to_f
        @b * 0.5
      end
    end
    item = SampleData.new(41)
    item.b += 1
    puts item.b
    puts item.to_f
    class Point
      attr_reader :x
      attr_accessor :y
      def initialize(x, y)
        @x = x
        @y = y
        @origin = @x + @y
      end
      def dot(other)
        x * other.x + self.y * other.y
      end
      def shift(n)
        @x += n
        @y = @origin + @x
      end
      def scaled(n)
        if n == 0
          0
        else
          x + scaled(n - 1)
        end
      end
    end

    class Counter
      attr_accessor :label
      def initialize
        @label = 'start'
        @value = 0
      end
      def bump
        @value += 1
      end
      def x
        @value
      end
    end
    Pair = Struct.new(:x, :y)
    def adjust(pair, n)
      pair.x = pair.y ^ n
      pair.x
    end
    p1 = Point.new(2, 3)
    p2 = Point.new(3, 4)
    a = p1
    100.times { |i| Point.new(i, -i) }
    puts p1.dot(p2)
    puts a.shift(3)
    p1.y += p2.y
    puts a.y
    puts p1.scaled(5)
    puts p2.x
    counter = Counter.new
    puts counter.label
    counter.label = 'after'
    puts counter.label
    pair = Pair.new(counter.bump, counter.bump)
    puts pair.x
    puts pair.y
    puts adjust(pair, 9)
    puts pair.x
    puts counter.x
    puts Point.new(3, 4).dot(p1)
    if 0 then puts 'zero is truthy' end
    unless nil then puts 'nil is falsey' end
    while nil do puts 'unreachable' end
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise out unless status.success? && out.include?('native output matches CRuby')
  end

  File.write(file, <<~'RUBY')
    class Store
      attr_reader :values
      def initialize(values)
        @values = values
      end
      def update(i, n)
        a = @values
        a[i] = n
        a[i]
      end
    end
    def maybe(n)
      if n > 0 then n else nil end
    end
    a = [1, 2]
    s = Store.new(a)
    n = 2
    2.times do |i|
      a[i] = 7
      n = s.update(i, maybe(i))
      puts a[i]
    end
    puts n
    puts s.values
    puts maybe(0).nil?
  RUBY
  out, status = Open3.capture2e(hgb, '--diff', file)
  raise out unless status.success? && out.include?('native output matches CRuby')

  klass = 'class Box; attr_reader :x; def initialize(x); @x = x; end; end; '
  [
    "#{klass}Box.new", "#{klass}Box.new(0).x(2)", "#{klass}Box.new(1).x = 4",
    "#{klass}b = Box.new(1); b.missing", "#{klass}b = Box.new(1); b = Box.new(true)",
    "#{klass}class Box; end", 'class A < B; end', 'class A; def f; @missing; end; end',
    'S = Struct.new(:a, :a)', 'S = Struct.new(:a); S.new(1, 2)',
    'class Box; def initialize(x); @x = x if x; end; end',
    "#: (Array[Integer]) -> Integer\ndef get(a); a[5]; end"
  ].each do |invalid|
    File.write(file, invalid)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "expected rejection: #{invalid}\n#{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end
end
