# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-array-pool') do |dir|
  compare = lambda do |name, source|
    file = File.join(dir, "#{name}.rb")
    File.write(file, source)
    %w[none all].each do |passes|
      out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
      raise "#{name} (#{passes}): #{out}" unless status.success? && out.include?('native output matches CRuby')
    end
  end

  compare.call('lifetime', <<~'RUBY')
    def make(i)
      row = Array.new(4, i)
      row[1] = nil
      row[9] = i + 20
      row
    end

    def update(row)
      row[-1] += 7
      row
    end

    def last(n)
      current = [11]
      before = current
      i = 0
      while i < n
        current = make(i)
        other = update(current)
        i += 1
        next if i == 2
        break if i == 4
        p other[-1]
      end
      p before
      current
    end
    p last(0)
    p last(2)
    p last(4)
    p last(3)
  RUBY

  compare.call('refill', <<~'RUBY')
    a = [1, 2, 3]
    b = Array.new(2, 5)
    i = 0
    while i < 5
      a[10] = i + 20
      a = [a[-1], nil, a[0] + 1]
      p a[-3], a[-4], a[1], a[2], a[10]
      b = Array.new(b.length + 1, b[0])
      p b[-1], b.length
      b[0] = nil
      b = Array.new(4, b[0])
      p b[-1]
      b = Array.new(4, i)
      p b[0], b[-1]
      i += 1
    end
  RUBY

  compare.call('escape', <<~'RUBY')
    Box = Struct.new(:row)
    BASE = [12, 13]
    def choose(old, i)
      if i == 1
        old
      else
        [i, i + 1]
      end
    end

    def save(box, n)
      box.row = [n, n + 1]
    end

    a = [8, 9]
    first = a
    i = 0
    while i < 4
      a = [a[-1], i]
      i += 1
    end
    p first, a[-1]

    carried = BASE
    i = 0
    while i < 4
      carried = choose(carried, i)
      carried[0] += 20
      p carried
      i += 1
    end
    p BASE

    rows = []
    i = 0
    while i < 4
      row = choose(BASE, i)
      rows.push(row)
      i += 1
    end
    p rows[0][-1], rows[1][0], rows[2][0]

    box = Box.new(BASE)
    i = 0
    while i < 4
      temp = choose(BASE, i)
      save(box, i) if i == 0
      i += 1
    end
    p box.row[-1]

    kept = BASE
    i = 0
    while i < 4
      i += 1
      next if i == 4
      kept = choose(BASE, i)
    end
    p kept

    kept = BASE
    i = 0
    while i < 4
      break if i == 2
      kept = choose(BASE, i + 2)
      i += 1
    end
    p kept

    class Sink
      def initialize(row); @row = row; end
      def first(row); @row = row; end
      def row; @row; end
    end
    sink = Sink.new(BASE)
    i = 0
    while i < 3
      fresh = choose(BASE, i + 3)
      sink.first(fresh) if i == 0
      i += 1
    end
    p sink.row
  RUBY

  compare.call('generators', <<~'RUBY')
    STEPS = [-1, 0, 1]
    def hits(row, i)
      STEPS.sum { |j|
        STEPS.count { |k| row[(i + j + k) % row.length] == 1 }
      }
    end

    def advance(row)
      Array.new(row.length) { |i|
        n = hits(row, i)
        if n == 4
          row[i]
        else
          n == 3 ? 1 : 0
        end
      }
    end

    row = [1, 0, 0, 1, 1, 0, 1]
    original = row
    i = 0
    while i < 9
      i += 1
      next if i == 4
      row = advance(row)
      p row
      break if i == 8
    end
    p row, original, STEPS

    # Alternate variable-length results, holes and shifted inputs. An
    # empty range must not expose the previous payload.
    i = 0
    while i < 9
      row = (-1...i - 2).map { |j| row[j] }
      p row
      row[10] = i
      row[1] = nil
      p row.shift
      i += 1
    end
    p row, original

    i = 0
    while i < 7
      row = Array.new(i % 4 + 1) { 9 }
      p row
      row[0] = i
      i += 1
    end
    p row

    def scratch(index)
      temp = (0..index).map { |j| index - j }
      temp[0]
    end

    i = 0
    while i < 5
      row = Array.new(17) { |j| scratch(j) + i }
      p row
      i += 1
    end
    p row
  RUBY

  compare.call('generator_escape', <<~'RUBY')
    class Archive
      def initialize(row); @row = row; end
      def first(row); @row = row; 1; end
      def row; @row; end
    end

    row = [5, 6]
    archive = Archive.new(row)
    i = 0
    while i < 5
      row = Array.new(2) { |j|
        count = [0].count { |x| archive.first(row) == 1 }
        row[j] + count
      }
      i += 1
    end
    p archive.row, row

    def remember(rows, row)
      rows.push(row)
      2
    end

    rows = [row]
    i = 0
    while i < 6
      row = (0...remember(rows, row)).map { |j| row[j] + 1 }
      i += 1
    end
    p rows[0][0], rows[2][1], rows[5][0], row
  RUBY

  compare.call('carried', <<~'RUBY')
    def mk(x)
      [x, x + 1]
    end

    def run(a)
      i = 0
      while i < 3
        a = [a[-1] + 1, i]
        i += 1
      end
      a
    end

    a = mk(0)
    i = 0
    while i < 5
      p a
      a = mk(i)
      i += 1
    end
    p a

    a = [10]
    i = 0
    while i < 5
      a = mk(i) if i % 2 == 0
      p a
      i += 1
    end
    p a

    a = [1]
    b = [2]
    i = 0
    while i < 4
      c = a[-1] + b[-1]
      a = [c, i]
      b = mk(c)
      i += 1
    end
    p a, b

    a = [9]
    i = 0
    while i < 10
      a = mk(i)
      i += 1
      next if i == 2
      break if i == 5
      p a
    end
    p a

    a = [1]
    b = a
    i = 0
    while i < 3
      a = mk(i)
      b[0] += 1
      i += 1
    end
    p a, b

    p run([5])

    a = [1]
    b = [2]
    i = 0
    while i < 3
      a = mk(i)
      j = 0
      while j < 3
        b = [a[0] + j]
        j += 1
      end
      p a, b
      i += 1
    end
    p a, b

    a = [1, nil]
    i = 0
    while i < 5
      a[-1] = i
      a[10] = i + 20 if i == 2
      a = [a[-1], a[0]]
      i += 1
    end
    p a
  RUBY
end
