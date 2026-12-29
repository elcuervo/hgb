# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-scans') do |dir|
  file = File.join(dir, 'scans.rb')
  exe = File.join(dir, 'scans')
  File.write(file, <<~'RUBY')
    class Table
      attr_reader :items, :stride
      def initialize(items, stride)
        @items = items
        @stride = stride
      end
    end
    def sum(t, rows, r, stop, acc)
      while r < stop
        y = 0
        while y < rows
          x = 0
          while x < t.stride
            acc += t.items[y * t.stride + x] + t.items[x - 1]
            x += 1
          end
          y += 1
        end
        r += 1
      end
      p r
      p acc
    end
    def periodic(list, i, stop, acc)
      while i < stop
        acc += list[i % 3]
        i += 1
      end
      p acc, i
    end
    periodic([3, 1, 5], -7, 27, -61)
    periodic([3, 1, 5], 0, 2, 4)
    periodic([3, -1, 5], 0, 53, 1)
    periodic([], 2, 2, 42)
    periodic([2, 1], 0, 2, 15)
    periodic([4000000000000000000, 0, 0], 0, 12, -9000000000000000000)
    tables = [Table.new([1], 1), Table.new([2, 3], 2)]
    k = 0
    count = 0
    while k < 21
      count += tables[k & 1].items.size
      k += 1
    end
    p count, k
    data = [-4, 7, -6, 1]
    t = Table.new(data, 2)
    sum(t, 2, -4, 3, 12)
    data[0] = 9
    sum(t, 2, -6, -2, -11)
    sum(t, 4, 1, 1, 5)
    sum(t, 4, 2, -1, 5)
    sum(t, 0, -3, 7, 5)

    # Both the product and the single-scan delta can exceed i64 even when
    # each original addition fits. Neither case may introduce a trap.
    def run(values, rounds, total)
      r = 0
      while r < rounds
        i = 0
        while i < values.length
          total += values[i]
          i += 1
        end
        r += 1
      end
      total
    end
    p run([4611686018427387904], 3, -9223372036854775808)
    p run([9223372036854775807, 1], 1, -9223372036854775808)
    p run([-7, 7], 6, 5)
    # The entry test and the translated backedge share a computed bound.
    def rounds_after(values, start, limit)
      total = 0
      r = 0
      while r < limit - start
        i = 0
        while i < values.length
          total += values[i]
          i += 1
        end
        r += 1
      end
      p total, r
    end
    rounds_after([2, -1], 4, 9)
    rounds_after([2, -1], 5, 3)
    r = -2
    n = 14
    while r < 3
      i = 0
      while i < 4
        n -= data[i]
        i += 1
      end
      r += 1
    end
    p n

    class Changing
      def initialize(a)
        @a = a
      end
      def items
        a = @a
        a[0] += 1
        a
      end
    end
    c = Changing.new(data)
    changing = [c]
    k = 0
    count = 0
    while k < 7
      count += changing[k % 1].items.length
      k += 1
    end
    p count, data[0]
    r = 0
    n = 0
    while r < 3
      i = 0
      while i < 2
        n += c.items[i]
        i += 1
      end
      r += 1
    end
    p data[0]
    p n
    r = 0
    while r < 3
      i = 0
      while i < 2
        n += data[i + r]
        i += 1
      end
      r += 1
    end
    p n
    r = 0
    while r < 3
      i = 0
      while i < 2
        n += t.items[i]
        data[i] += 1
        i += 1
      end
      r += 1
    end
    p n
    p data[1]
    # Neither a loop bound nor a term may depend on the carried sum.
    r = 0
    n = 1
    while r < 100 - n
      i = 0
      while i < 1
        n += data[i]
        i += 1
      end
      r += 1
    end
    p n
    r = 0
    while r < 4
      i = 0
      while i < 1
        n += data[i] + n
        i += 1
      end
      r += 1
    end
    p n
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  # The final sum fits, but the second scan crosses an i64 limit before
  # coming back. Preserve the native overflow trap in both directions.
  File.write(file, <<~'RUBY')
    n = (ARGV[0] || 0).to_i
    d = (ARGV[1] || 0).to_i
    a = [3 * d, -2 * d]
    r = 0
    while r < 2
      i = 0
      while i < a.length
        n += a[i]
        i += 1
      end
      r += 1
    end
    p n
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, file, '--passes', passes, '-o', exe)
    raise out unless status.success?
    [[(1 << 63) - 4, 1], [3 - (1 << 63), -1]].each do |n, d|
      out, err, status = Open3.capture3(exe, n.to_s, d.to_s)
      raise "#{passes}: missing prefix overflow: #{out}#{err}" if status.success? || !out.empty?
    end
  end
end
