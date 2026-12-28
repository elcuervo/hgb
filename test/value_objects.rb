# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-value-objects') do |dir|
  file = File.join(dir, 'objects.rb')
  compare = lambda do |eligible, source|
    File.write(file, source)
    # Matching output alone would also pass if the optimization never ran.
    report, status = Open3.capture2e(hgb, '--inspect', '--optimizations', file, '--passes', 'values')
    raise report unless status.success? && report.match?(/^values:\d+ .*\bapply\b/) == eligible

    %w[none values].each do |passes|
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

  # A singleton, indirect mutation, generated writers, captured objects,
  # and an observed string must all retain their pooled representation.
  compare.call(false, <<~'RUBY')
    module Units
      @step = 3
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
    meter = Meter.new(7)
    cell = Cell.new(0)
    other = cell
    update(meter, other)
    puts meter.value
    puts cell.value
    puts Label.new('ready').name
    puts Entry.new(Key.new(42)).key.code
  RUBY
end
