# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-iteration') do |dir|
  file = File.join(dir, 'case.rb')
  compare = lambda do |code|
    File.write(file, code)
    %w[all none].each do |passes|
      out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
      raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
    end
  end

  compare.call(<<~'RUBY')
    total = -11
    (-19..11).each { |i| total += i % 4 }
    puts total
    (5...59).each { |i| total += i % 7 }
    puts total
    10.times { |i| total += i }
    puts total
    (6..6).each { |i| total += i % 1 }
    (5...5).each { |i| total += i }
    (11..5).each { |i| total += i }
    puts total
    (9223372036854775805..9223372036854775807).each { |i| total += i % 3 }
    puts total
    (1..7).each { |i| total += i % 9223372036854775807 }
    puts total
    (1..7).each { |i| total += i % -3 }
    puts total
    (1..20).each { |i| total += i; break if i == 4 }
    puts total
  RUBY

  compare.call(<<~'RUBY')
    def repeated(data, size, rounds)
      r = 0
      total = 0
      while r < rounds
        scratch = Array.new(size, 0)
        j = 0
        while j < data.length
          scratch[j % size] += data[j]
          j += 1
        end
        total += scratch[r % size]
        r += 1
      end
      total
    end
    values = [-7, 6, 1, 10, 3]
    puts repeated(values, -1, 0)
    puts repeated(values, 3, 1)
    puts repeated(values, 2, 7)
    i = 0
    result = 0
    while i < 5
      bins = Array.new(2, 1)
      j = 0
      while j < 5
        bins[j % 2] += values[j] * i
        j += 1
      end
      result += bins[i % 2]
      i += 1
    end
    puts result
  RUBY

  compare.call(<<~'RUBY')
    def record(log, x)
      log << x
      x
    end
    log = Array.new
    sum = 0
    (record(log, -2)..record(log, 3)).each do |i|
      next if i == 2
      sum += i
      i += 99
    end
    puts log
    puts sum
    (4...4).each { raise 'empty' }
    (3..1).each { raise 'descending' }
    (9223372036854775806..9223372036854775807).each { |i| puts i; next }
    (1...5).each do |i|
      break if i == 4
      5.times do |j|
        next if j == 1
        break if j == 3
        puts i * 10 + j
      end
    end
    i = 0
    while i < 6
      i += 1
      next unless i > 1
      break if i == 4
      puts i
    end
    puts i
    a = Array.new(4) { |i| record(log, i * i) }
    puts log
    puts i
    a.each_with_index do |x, index|
      a << 42 if index == 0
      a[2] = nil if index == 1
      next if x.nil?
      puts x + index
      index = 100
    end
    b = a
    a.each do |x|
      a = [0]
      puts x
    end
    puts b
    puts a
    Array.new(0) { |k| record(log, k) }.each { raise 'zero trip' }
    puts log
  RUBY

  compare.call(<<~'RUBY')
    module Meter
      @n = 1
      def self.read
        @n
      end
      def self.add(n)
        @n += n
      end
    end
    class Point
      attr_reader :x
      def initialize(x:)
        @x = Point.offset(x)
      end
      def self.offset(n)
        n + 2
      end
      def offset(n)
        @x - n
      end
      def sum(m, left:, right:)
        @x + m + left * 10 + right
      end
    end
    define_method(:answer) { 42 }
    define_method(:pair) do |a, b|
      a * 10 + b
    end
    def named(left:, right:)
      pair(left, right)
    end
    puts answer
    p = Point.new(x: 3)
    puts p.offset(1)
    puts p.sum(2, right: Meter.add(3), left: Meter.add(7))
    puts named(right: Meter.add(1), left: Meter.add(2))
    puts Meter.read
    puts true || Meter.add(100) > 0 && false
    puts false && Meter.add(10) < 0 || true
    puts Meter.read
    puts !false
    puts !0
    puts !nil
    x = [0, nil]
    puts x[0] || 42
    puts x[1] || 43
    puts x[1] && 44
    puts false || 5 > 3 && 7 == 7
  RUBY

  compare.call(<<~'RUBY')
    def shift(x, y)
      x << y
    end
    mask = (1 << 4) - 1
    puts mask
    puts 2 & 1 << 1
    puts 1 << 2 + 1
    puts (1 << 62) >> 4
    puts (-1 << 63) >> 63
    puts shift(-2, -1)
    puts shift(0, 1000)
    puts -3 >> 1
    puts -3 >> 100
    puts 2 >> -5
    count = -9223372036854775808
    puts shift(-5, count)
    a = [7, -2]
    a[1] <<= 3
    a[0] >>= 1
    puts a
    n = 4
    n <<= 5
    n >>= -1
    puts n
  RUBY

  [
    'next', 'break', '2.times { break 7 }', '1.each { |x| puts x }',
    'a = [2]; a.each_with_index { |i, i| puts i }', 'puts (1..2)',
    'def add(x:, y:); x + y; end; add(x: 1, x: 2)',
    'def add(x:, y:); x + y; end; add(x: 1, z: 2)',
    'def add(x:, y:); x + y; end; add(1, 2)',
    'def add(x, y); x + y; end; add(x: 1, y: 2)',
    'x = 3; define_method(:bad) { x }', 'module A; def f; 1; end; end',
    'class A; def self.x; @missing; end; end', 'Array.new(2) { |x| true }'
  ].each do |bad|
    File.write(file, bad)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "expected rejection for #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end

  File.write(file, "n = ARGV[0].to_i\nputs 12\nputs 1 << n\n")
  exe = File.join(dir, 'shift')
  out, status = Open3.capture2e(hgb, file, '-o', exe)
  raise out unless status.success?

  [63, 64, 999].each do |n|
    out, err, status = Open3.capture3(exe, n.to_s)
    raise "missing overflow at #{n}: #{out}#{err}" if status.success? || out != "12\n"
  end
end
