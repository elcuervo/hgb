# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-graphs') do |dir|
  file = File.join(dir, 'graph.rb')
  compare = lambda do |code|
    File.write(file, code)
    %w[all none].each do |passes|
      out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
      raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
    end
  end

  compare.call(<<~'RUBY')
    class Link
      attr_accessor :next_link, :item
      def initialize(item, tail) = (@item = item; @next_link = tail)
    end
    def choose(head, n)
      n == 0 ? nil : head
    end
    def total(node)
      if node == nil
        return 0
      end
      node.item + total(node.next_link)
    end
    top = nil
    5.times { |i| top = Link.new(i, top) }
    puts total(top)
    puts total(choose(top, 0))
    cur = top
    previous = nil
    while cur != nil
      tail = cur.next_link
      cur.next_link = previous
      previous = cur
      cur = tail
    end
    puts previous.item
    puts top.next_link.nil?
    puts top.item
    first = previous.next_link
    first.item = 90
    puts total(previous)
    nodes = [Link.new(1, nil), Link.new(2, nil)]
    nodes << Link.new(3, nil)
    nodes[-1].item = 99
    puts nodes[2].item
    puts nodes[3].nil?
    puts nodes[-4].nil?
    puts !nodes[-3]
  RUBY

  compare.call(<<~'RUBY')
    class Bucket
      DEFAULT = [-1, 2]
      def initialize(items)
        @items = items
      end
      #: () -> Array[Integer]
      def items
        @items || DEFAULT
      end
      #: (Integer) -> Integer
      def scaled(n)
        n * @items.length
      end
    end
    class Other
      DEFAULT = [11]
      def initialize
        @count = 0
      end
      def items
        DEFAULT
      end
    end
    bins = Array.new(5) { |i| Bucket.new(i.even? ? [i] : nil) }
    shared = bins[1].items
    shared[0] = 40
    puts bins[3].items[0]
    puts bins[0].items[0]
    puts bins[4].scaled(8)
    puts Other.new.items[0]
    puts 0 ** 0
    puts (-3) ** 5
    puts 7 ** 2 ** 2
  RUBY

  compare.call(<<~'RUBY')
    SCALE = 0.125
    class Body
      attr_accessor :x
      def initialize(x)
        @x = x
      end
    end
    bodies = []
    bodies.push(Body.new(3.0 * SCALE))
    bodies.push(Body.new(-2.5e-1))
    b = bodies[0]
    b.x = b.x + bodies[1].x
    p bodies[0].x
    puts bodies.length
  RUBY

  base = 'class Box; attr_reader :value; def initialize(v); @value = v; end; end; '
  [
    "#{base}x = 1; x = Box.new(2) if true",
    "#{base}a = [1]; x = a[1]; x = Box.new(2) if true",
    "#{base}x = Box.new(1); x = Box.new(nil); x = Box.new(Box.new(2))",
    "#{base}a = [Box.new(1)]; a.push(3)",
    "#{base}a = []; a.push(Box.new(1)); a.push('hi')",
    "class A\n#: (Integer) -> bool\ndef yes(n)\n n + 1\nend\nend",
    'x = {}; x[1] = 2', 'x = {}; x["s"] = true'
  ].each do |bad|
    File.write(file, bad)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "expected rejection for #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end

  # nil never denotes the first allocated instance, even for constant methods.
  File.write(file, <<~'RUBY')
    class Item
      def initialize
        @id = 0
      end
      def size_of_item
        5
      end
    end
    items = [Item.new]
    puts items[0].size_of_item
    puts items[1].size_of_item
  RUBY
  exe = File.join(dir, 'trap')
  out, status = Open3.capture2e(hgb, file, '-o', exe)
  raise out unless status.success?

  out, err, status = Open3.capture3(exe)
  raise "expected nil receiver trap: #{out}#{err}" if status.success? || out != "5\n"
end
