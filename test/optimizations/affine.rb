# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-affine') do |dir|
  file = File.join(dir, 'affine.rb')
  exe = File.join(dir, 'affine')
  File.write(file, <<~'RUBY')
    def advance(n)
      value = 1
      while n > 0
        value = (value * 48271) % 2147483647
        n -= 1
      end
      puts n
      value
    end

    def forward(x, i, limit)
      while limit > i
        x = (12 + 5 * x) % 97
        i += 1
      end
      puts i
      x
    end

    def backward(x, i, limit)
      until i < limit
        i -= 1
        x = (x * 3 + 123) % 2305843009213693951
      end
      puts i
      x
    end

    # The original updates fit i64, but squared coefficients can exceed it.
    def inclusive(x, i, limit)
      while i <= limit
        x = (x * 2147483648 + 2147483647) % 4294967296
        i += 1
      end
      puts i
      x
    end

    def indexed(x, i, limit)
      while limit > i
        x = (i + 31 * x) % 65521
        i += 1
      end
      puts i
      x
    end

    def predecrement(x, i, limit)
      until i < limit
        i -= 1
        x = (x * 3 + i) % 2305843009213693951
      end
      puts i
      x
    end

    # The second multiplication can overflow. A residue bound is required
    # even when the first checked update succeeds.
    def unsafe(x, i)
      while i > 0
        x = (x * 2) % 4611686018427387905
        i -= 1
      end
      x
    end

    mode = ARGV[0].to_i
    seed = ARGV[1].to_i
    first = ARGV[2].to_i
    last = ARGV[3].to_i
    puts 17
    if mode == 1
      puts forward(seed, first, last)
    end
    if mode == 2
      puts backward(seed, first, last)
    end
    if mode == 3
      puts inclusive(seed, first, last)
    end
    if mode == 4
      puts unsafe(seed, first)
    end
    if mode == 5
      puts indexed(seed, first, last)
    end
    if mode == 6
      i = first
      x = seed
      while i < last
        x = ((x * 13) ^ i) % 31
        i += 1
      end
      puts x
      puts i
      i = first
      x = seed
      while i < last
        x = (i | (31 * x)) % 31
        i += 1
      end
      puts x
      i = first
      x = seed
      while i < last
        x = ((x * 17) & i) % 31
        i += 1
      end
      puts x
    end
    if mode == 0
      puts indexed(seed, first, last)
      puts predecrement(seed, last, first)
      i = first
      x = seed
      while i <= last
        x = (x + i) % 12
        i += 1
      end
      puts x
      puts i
      puts advance(first)
      puts advance(last)
      puts forward(seed, first, last)
      puts backward(seed, last, first)
      puts inclusive(seed, first, last)
      puts unsafe(seed, 4)
      i = first
      x = seed
      while i < last
        x = (x * 0 + 25) % 1
        i += 1
      end
      puts x
      puts i

      # Changing bounds, non-unit steps and negative coefficients stay scalar.
      x = 9
      i = 0
      while i < x
        x = (x * 2 + 1) % 11
        i += 1
      end
      puts x
      puts i
      while i < 17
        x = (x * 7) % 13
        i += 2
      end
      puts x
      puts i
      while i > 0
        x = (x * -3 + 7) % 11
        i -= 1
      end
      puts x

      # A wide slot must not be narrowed even if the next residue is small.
      w = 1 << 80
      j = 0
      while j < 4
        w = (w * 13 + 1) % 101
        j += 1
      end
      puts w
    end
  RUBY

  min = -(1 << 63)
  max = -min - 1
  good = [[0, -23, -4, 133], [0, 9, 5, 5], [0, 0, 9, -3], [0, 99, -1, 0],
          [1, max, 7, 7], [2, min, -3, 0], [3, max, 5, 4], [4, 1 << 61, 1, 0],
          [5, 0, min, min + 67], [5, 0, max - 2_031_119, max - 2_031_117]]
  bad = [[1, max, 0, 1], [1, min, 0, 2], [1, max / 5, 0, 5], [4, 1 << 61, 2, 0],
         [2, 1, min + 1, min], [3, 2, max - 1, max],
         [5, max, 0, 1], [5, 0, max - 2, max]]
  good.concat([[6, 30, 0, 32], [6, 1, 31, 32], [6, 0, 31, 32], [6, 13, 0, 33],
               [6, -2, -1, 15], [6, 31, 0, 25], [6, max, 4, 4], [6, 1, 6, 5]])
  bad << [6, max, 0, 1]
  %w[none reduction all].each do |passes|
    out, status = Open3.capture2e(hgb, file, '--passes', passes, '-o', exe)
    raise out unless status.success?
    good.each do |values|
      args = values.map(&:to_s)
      expected, ruby = Open3.capture2e('ruby', '--disable-gems', file, *args)
      actual, native = Open3.capture2e(exe, *args)
      raise "#{passes} #{values}: #{actual.inspect} != #{expected.inspect}" unless ruby.success? && native.success? && actual == expected
    end
    bad.each do |values|
      out, err, status = Open3.capture3(exe, *values.map(&:to_s))
      raise "#{passes} #{values}: #{out}#{err}" unless !status.success? && out == "17\n" && err.include?('integer_overflow')
    end
    next if passes == 'none'

    # Shift by three to turn this affine recurrence into a geometric one.
    # Its unsigned trip count spans both endpoints of the signed domain.
    expected = (10 * 5.pow(max - min, 97) - 3) % 97
    Open3.popen2e(exe, '1', '7', min.to_s, max.to_s) do |_, output, child|
      unless child.join(5)
        Process.kill('KILL', child.pid)
        raise "#{passes}: failed to reduce the full-width count"
      end
      actual = output.read
      raise "#{passes}: #{actual}" unless child.value.success? && actual == "17\n#{max}\n#{expected}\n"
    end
  end

  # Bisection must be able to disable every reduction, including the first.
  report, status = Open3.capture2e(hgb, '--inspect', '--optimizations', file, '--passes', 'reduction', '--limit', '0')
  mixes = report.lines.grep(/^reduction:\d+ .*bounded bitwise mix/)
  raise report unless mixes.size == 3 && mixes.all? { |line| line.include?('disabled #') }
  decisions = report.lines.grep(/^reduction:\d+ .*modular affine/)
  raise report unless status.success? && decisions.size == 8 && decisions.all? { |line| line.include?('disabled #') }
end
