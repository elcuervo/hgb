# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-value-objects') do |dir|
  file = File.join(dir, 'objects.rb')
  compare = lambda do |eligible, source, stack: 0|
    File.write(file, source)
    # Matching output alone would also pass if the optimization never ran.
    report, status = Open3.capture2e(hgb, '--inspect', '--optimizations', file, '--passes', 'values')
    raise report unless status.success? && report.match?(/^values:\d+ .*\bapply\b/) == eligible
    raise report unless report.lines.grep(/^values:\d+ .*\bapply\b.*stack object/).size == stack

    %w[none values all].each do |passes|
      out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
      raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
    end
  end

  compare.call(true, <<~'RUBY')
    class Step
      attr_reader :dx, :dy, :note
      def initialize(x, y, note)
        @dx = x
        @dy = y
        @note = note
        @forward = x > 0
        @factor = 1.5
      end
      def dot(other)
        @dx * other.dx + @dy * other.dy
      end
      def weight
        if @forward then @factor else 0.5 end
      end
      def unchanged
        self
      end
    end
    def note(n)
      if n > 0 then n else nil end
    end
    def build(n)
      Step.new(n, n + 1, note(n))
    end
    def choose(first, a, b)
      if first then a else b end
    end
    current = build(-3)
    original = current
    sum = 0
    i = 0
    while i < 12
      current = choose(i < 5, original, build(i))
      sum += current.unchanged.dot(build(i + 2))
      i += 1
    end
    puts sum
    puts current.note
    puts original.note.nil?
    puts current.weight
    puts original.weight
  RUBY

  # Dropping unread strings must not drop or reorder their initializers.
  compare.call(true, <<~'RUBY')
    module Tickets
      @number = 0
      def self.take
        @number += 1
        'tag'
      end
      def self.count
        @number
      end
    end
    class Receipt
      attr_reader :total
      def initialize(n)
        @tag = Tickets.take
        @total = n + Tickets.count
        @stamp = Tickets.take
      end
    end
    def issue(n)
      Receipt.new(n)
    end
    puts issue(10).total
    puts issue(20).total
    puts Tickets.count
  RUBY

  # Local and published instances share the same field methods. Nested
  # arguments update the receiver before the outer call borrows it.
  compare.call(true, <<~'RUBY', stack: 3)
    class Tally
      attr_accessor :n
      def initialize(n)
        @n = n
      end
      def advance(delta)
        @n += delta
        @n * 2
      end
    end
    def make(n)
      Tally.new(n)
    end
    saved = make(10)
    alias_of_saved = saved
    carried = Tally.new(-1)
    total = 0
    i = 0
    while i < 8
      current = Tally.new(i)
      current.advance(current.advance(2))
      current.n += i
      carried = Tally.new(current.n) if i.odd?
      total += carried.advance(1) + current.n
      i += 1
    end
    puts total
    puts carried.n
    alias_of_saved.n = carried.n
    puts saved.advance(Tally.new(4).n)
  RUBY

  # The same reader must work for stack temporaries and published handles.
  compare.call(true, <<~'RUBY', stack: 2)
    Box = Struct.new(:n)
    def read_n(box)
      box.n
    end
    def twice(box)
      read_n(box) * 2
    end
    def bump(box)
      box.n += 1
    end
    def follow(box)
      box.n > 0 ? box.n : follow(box)
    end
    saved = Box.new(5)
    other = saved
    local = Box.new(3)
    recursive = Box.new(2)
    changed = Box.new(7)
    puts twice(local)
    local.n = 10
    puts twice(local)
    puts twice(Box.new(4))
    other.n = 9
    puts twice(saved)
    puts follow(recursive)
    bump(changed)
    puts changed.n
  RUBY

  # One record escapes, another with the same layout is local. Preserve
  # initializer order, including a different key order and a text payload.
  compare.call(true, <<~'RUBY', stack: 1)
    def note(log, n)
      log << n
      n
    end
    log = []
    kept = [{ name: "old", amount: 17 }]
    i = 0
    while i < 4
      row = { amount: note(log, i), name: note(log, i + 8).to_s }
      puts row[:name]
      puts row[:amount] + kept[0][:amount]
      i += 1
    end
    p log
    puts kept[0][:name]
  RUBY

  # Replacing a binding with an older handle, publishing self through a
  # method and retaining a while-local beyond the loop all prevent promotion.
  compare.call(false, <<~'RUBY')
    class Cell
      attr_accessor :n
      def initialize(n)
        @n = n
      end
      def save(items)
        items << self
        @n
      end
    end
    items = []
    old = Cell.new(20)
    current = Cell.new(0)
    i = 0
    while i < 3
      current = old if i == 1
      current.n += 1
      sent = Cell.new(i)
      sent.save(items)
      last = Cell.new(i + 1)
      i += 1
    end
    puts old.n
    puts items[0].n
    puts items[2].n
    puts last.n
  RUBY

  compare.call(true, <<~'RUBY')
    module Scale
      @step = 3
      @bias = -2
      def self.apply(x)
        x * @step + @bias
      end
    end
    puts Scale.apply(7)
    puts Scale.apply(-8)
  RUBY

  # A mutable singleton, indirect mutation, generated writers, and captured
  # or aliased objects must all retain their pooled representation.
  compare.call(false, <<~'RUBY')
    module Units
      @step = 3
      def self.advance
        @step += 1
      end
      def self.step
        @step
      end
    end
    class Meter
      attr_reader :value
      def initialize(n)
        @value = n
      end
      def advance
        @value += Units.step
      end
      def twice
        advance
        advance
      end
    end
    class Cell
      attr_accessor :value
      def initialize(n)
        @value = n
      end
    end
    class Label
      attr_reader :name
      def initialize(name)
        @name = name
      end
    end
    class Key
      attr_reader :code
      def initialize(n)
        @code = n
      end
    end
    class Entry
      attr_reader :key
      def initialize(key)
        @key = key
      end
    end
    def update(meter, cell)
      cell.value = meter.twice
    end
    Units.advance
    meter = Meter.new(7)
    cell = Cell.new(0)
    other = cell
    update(meter, other)
    puts meter.value
    puts cell.value
    label = Label.new('ready')
    copy = label
    puts copy.name
    puts Entry.new(Key.new(42)).key.code
  RUBY
end
