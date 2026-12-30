# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-scalar-updates') do |dir|
  file = File.join(dir, 'updates.rb')
  exe = File.join(dir, 'updates')
  File.write(file, <<~'RUBY')
    class Sample
      attr_reader :value, :group
      def initialize(value, group)
        @value = value
        @group = group
        @label = 'sample'
      end
    end

    def make(group:, value:)
      Sample.new(value, group)
    end

    def fold(seed, i, stop)
      while i < stop
        item = make(value: i, group: 7)
        seed = (seed ^ item.value) + 1
        i += 1
      end
      puts i
      seed
    end

    def weight(i)
      left = Sample.new(i, 5)
      right = Sample.new(i | 1, 5)
      if left.value == right.value && left.group == right.group
        3
      else
        1
      end
    end

    def count(seed, i, stop)
      while i < stop
        seed += weight(i)
        i += 1
      end
      puts i
      seed
    end

    def observe(i)
      puts i
      i + 2
    end

    def observed(seed, i, stop)
      while i < stop
        seed = (seed ^ Sample.new(i, observe(i)).value) + 1
        i += 1
      end
      seed
    end

    def checked(seed, i, stop)
      while i < stop
        seed = (seed ^ Sample.new(i, i + 2).value) + 1
        i += 1
      end
      seed
    end

    class Counter
      attr_reader :value
      def initialize(seed)
        @value = seed
      end
      def pairs(i, stop)
        while i < stop
          @value = (@value ^ i) + 1
          @value = (@value ^ i) + 1
          i += 1
        end
        i
      end
      def advance(i, stop, mask)
        while i < stop
          @value = (@value ^ mask) + i
          @value = (@value ^ mask) + i
          i += 1
        end
        i
      end
    end

    Cell = Struct.new(:value)
    def pairs(cell, i, stop)
      while i < stop
        cell.value = (cell.value ^ i) + 1
        cell.value = (cell.value ^ i) + 1
        cell.value = (cell.value ^ i) + 1
        cell.value = (cell.value ^ i) + 1
        i += 1
      end
      i
    end

    def advance_local(x, i, stop, mask)
      while i < stop
        x = (x ^ mask) + i
        i += 1
      end
      x
    end

    def adjust(x)
      (x ^ 1) + 3
    end

    def apply(x, step)
      x = adjust(x + step)
      x = adjust(x + step)
      x = adjust(x + step)
      puts x
      x = adjust(x + step)
      x = adjust(x + step)
      x
    end

    mode = ARGV[0].to_i
    seed = ARGV[1].to_i
    first = ARGV[2].to_i
    stop = ARGV[3].to_i
    puts 17
    if mode == 0
      puts fold(seed, first, stop)
    end
    if mode == 1
      puts count(seed, first, stop)
    end
    if mode == 2
      puts observed(seed, first, stop)
    end
    if mode == 3
      puts checked(seed, first, stop)
    end
    if mode == 4
      puts apply(seed, first)
    end
    if mode == 6
      cell = Cell.new(seed)
      last = pairs(cell, first, stop)
      puts last
      puts cell.value
      counter = Counter.new(seed)
      puts counter.pairs(first, stop)
      puts counter.value
    end
    if mode == 5
      counter = Counter.new(seed)
      mask = ARGV[4].to_i
      puts counter.advance(first, stop, mask)
      puts counter.value
      puts advance_local(seed, first, stop, mask)
    end
  RUBY

  max = (1 << 63) - 1
  min = -max - 1
  cases = [0, 1, 15, 16, 17, 31, 32, 63, 64, 256, 1027, 8191].map { |n| [0, 0, 0, n] }
  cases += [[0, 96, 16, 318], [0, 128, 64, 1024], [0, -3, -6, 36], [0, 7, 5, 412],
            [0, max, 2, 1], [1, min, -7, 19], [1, 5, 8, 7], [1, max - 4, -1, 1],
            [1, 10, min, min + 17], [2, 0, 0, 16], [3, 0, max, max]]
  cases += [-9, -2, 0, 1, 2, 99].product([-3, 0, 1, 4]).map { |x, step| [4, x, step, 0] }
  cases << [4, min, max / 3, 0]
  cases += [0, 1, 3, 8, 37, 128, 501, -9, 1 << 62].map { |mask| [5, 17, 3, 4099, mask] }
  cases += [[5, min, 2, 14, 3], [5, 0, -3, 46, 7], [5, max, 0, 0, 0],
            [5, 3, 2, 13, 3], [5, 3, 2, 14, 3], [5, 3, 2, 15, 3]]
  cases += [-5, -2, 0, 1, 7].product([[-9, 8], [1, 2], [0, 23], [4, 4], [7, 3]]).map do |x, (i, stop)|
    [6, x, i, stop]
  end
  cases += [[6, max, 1, 2], [6, max - 4, 0, 1], [6, 9, max - 1, max]]
  cases += [0, 2, -4, -2].product([-7, 0, 1, 3, 4, 5, 7, 8]).map { |seed, i| [6, seed, i, i + 37] }
  cases += [[6, min, min, min + 1], [6, max - 1, 3, 4], [6, 0, max - 1, max]]
  failures = [[6, max, 0, 1], [6, max - 2, 0, 1],
              [6, max - 1, 0, 1], [6, max - 3, 1, 2], [6, max - 3, 3, 4],
              [6, max - 5, 5, 6], [6, min, -1, 0],
              [0, max, 0, 1], [0, max - 15, 0, 16], [0, max - 127, 0, 64],
              [1, max - 3, -1, 1], [3, 0, max - 1, max],
              [4, max - 5, 1, 0], [4, min, -1, 0],
              [5, max - 500, 0, 40, 7], [5, max - 1, 0, 128, 0], [5, 17, 3, 4099, max]]
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, file, '--passes', passes, '-o', exe)
    raise out unless status.success?
    cases.each do |values|
      args = values.map(&:to_s)
      expected, ruby = Open3.capture2e('ruby', '--disable-gems', file, *args)
      actual, native = Open3.capture2e(exe, *args)
      raise "#{passes} #{values}: #{actual.inspect} != #{expected.inspect}" unless ruby.success? && native.success? && actual == expected
    end
    failures.each do |values|
      out, err, status = Open3.capture3(exe, *values.map(&:to_s))
      raise "#{passes} #{values}: #{out}#{err}" unless !status.success? && out == "17\n" && err.include?('integer_overflow')
    end
    next if passes == 'none'

    # A power-of-two prefix has 2*b-4 carries. The parity sum crosses zero
    # with an unsigned delta larger than i64.MAX but no signed overflow.
    n = 1 << 48
    [[0, 0, 0, n, 92 * n], [1, min, -(1 << 61), 1 << 61, 0]].each do |mode, seed, first, stop, result|
      Open3.popen2e(exe, *[mode, seed, first, stop].map(&:to_s)) do |_, output, child|
        unless child.join(5)
          Process.kill('KILL', child.pid)
          raise "mode #{mode}: scalar updates not reduced"
        end
        actual = output.read
        raise actual unless child.value.success? && actual == "17\n#{stop}\n#{result}\n"
      end
    end
  end
end
