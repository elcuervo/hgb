# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-field-steps') do |dir|
  file = File.join(dir, 'steps.rb')
  exe = File.join(dir, 'steps')
  File.write(file, <<~'RUBY')
    class Steps
      attr_reader :a
      def initialize(a, b)
        @a = a
        @b = b
      end
      def apply(total, i, limit)
        while i < limit
          total += @a
          total += @b
          i += 1
        end
        puts i
        total
      end
    end

    module Offset
      @x = -3
      def self.apply
        i = 0
        total = 5
        while i < 7
          total += @x
          total += @x
          i += 1
        end
        total
      end
    end

    class Changing
      def initialize
        @step = 1
      end
      def step
        puts @step
        @step += 1
      end
      def run(other)
        i = 0
        total = 0
        while i < 4
          total += @step
          total += other.step
          i += 1
        end
        total
      end
    end

    class Optional
      def initialize(step)
        @step = step
      end
      def run(n)
        i = 0
        total = 0
        while i < n
          total += @step
          i += 1
        end
        total
      end
    end

    puts 17
    values = [3]
    item = Optional.new(values[1])
    total = item.run((ARGV[5] || 0).to_i)
    pair = Steps.new(ARGV[0].to_i, ARGV[1].to_i)
    puts pair.apply(ARGV[2].to_i, ARGV[3].to_i, ARGV[4].to_i)
    puts Offset.apply
    puts total
    x = Changing.new
    puts x.run(x)
    i = 0
    total = 3
    while i < 5
      total += pair.a
      i += 1
    end
    puts total
  RUBY

  min = -(1 << 63)
  max = -min - 1
  good = [[3, -5, 1, -8, 5], [0, 0, -1, 0, 7], [-2, 2, -1, -5, -4],
          [1, -1, max, 5, 5], [-1, 1, min, 7, 0], [0, min, max, 0, 1],
          [0, max / 3 + 1, min, 0, 5], [0, -max / 3, max, 0, 5]]
  # Overflow in a cancelling pair, in the very last prefix, or in skipped trips.
  bad = [[1, -1, max, 0, 5], [-1, 1, min, 0, 5], [5, -4, max - 8, 0, 5],
         [-5, 4, min + 8, 0, 5], [max, 0, min, 0, 6], [-2, 0, min + 3, 0, 7]]
  %w[none reduction all].each do |passes|
    out, status = Open3.capture2e(hgb, file, '--passes', passes, '-o', exe)
    raise out unless status.success?
    good.each do |values|
      args = values.map(&:to_s)
      expected, ruby = Open3.capture2e('ruby', '--disable-gems', file, *args)
      actual, native = Open3.capture2e(exe, *args)
      raise "#{passes} #{values}: #{actual.inspect} != #{expected.inspect}" unless ruby.success? && native.success? && expected == actual
    end
    out, err, status = Open3.capture3(exe, '1', '1', '1', '0', '5', '2')
    raise "#{passes} nil arithmetic: #{out}#{err}" unless !status.success? && out == "17\n"
    bad.each do |values|
      out, err, status = Open3.capture3(exe, *values.map(&:to_s))
      raise "#{passes} #{values}: #{out}#{err}" unless !status.success? && out == "17\n" && err.include?('integer_overflow')
    end
  end
end
