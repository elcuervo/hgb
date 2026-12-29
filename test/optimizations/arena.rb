# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-arena') do |dir|
  file = File.join(dir, 'arena.rb')
  compare = lambda do |pools, source|
    File.write(file, source)
    report, status = Open3.capture2e(hgb, '--inspect', '--optimizations', file, '--passes', 'arena')
    applied = report.lines.grep(/^arena:\d+ .*\bapply\b/)
    raise report unless status.success? && applied.map { |line| line.split(': ').last.split }.sort == pools.sort

    %w[none arena].each do |passes|
      out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
      raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
    end
  end

  # Discarding a call must not discard the caller's input or a previous
  # result. Nested calls can allocate or simply return a modified argument.
  compare.call([%w[buffers]] * 4, <<~'RUBY')
    def change(src, n)
      src.setbyte(0, n)
      src
    end
    def replace(src, n)
      copy = src.dup
      change(copy, n)
      copy
    end
    def nested(src, n)
      tmp = src.dup
      replace(tmp, n)
      tmp.setbyte(1, n)
      tmp
    end
    input = +"abcd"
    held = nested(input, 65)
    10.times do |i|
      nested(input, 66 + i)
      change(input, 75 + i)
    end
    puts held
    puts input
    puts nested(input, 90)
    puts replace("éé".b, 65).length
    puts "x" * 0
    puts "xy" * 2
  RUBY

  compare.call([], <<~'RUBY')
    def retain(store, src)
      copy = src.dup
      store << copy
      copy
    end
    saved = [+"first"]
    alias_store = saved
    4.times do |i|
      retain(alias_store, i.to_s)
    end
    saved.each { |s| puts s }
  RUBY

  # A helper can publish through an alias. Keep those pages and their mutable
  # buffers while reusing the intervening iterations' handles.
  compare.call([%w[objects buffers]], <<~'RUBY')
    class Page
      attr_reader :text
      def initialize
        @text = +""
      end
    end

    def publish(pages, page, index)
      pages << page if index.even?
      page.text.bytesize
    end

    first = Page.new
    first.text << "first"
    kept = [first]
    archive = kept
    8.times do |i|
      page = Page.new
      page.text << "entry #{i}: λ"
      puts publish(archive, page, i)
    end
    kept.each_with_index do |item, i|
      item.text << " / " << i.to_s
      puts item.text
    end
    puts first.text
  RUBY

  compare.call([], <<~'RUBY')
    class Holder
      attr_accessor :text
      def initialize
        @text = +""
      end
    end
    old = Holder.new
    kept = [old]
    3.times do |i|
      fresh = Holder.new
      fresh.text << i.to_s
      old.text = fresh.text if i == 1
    end
    puts kept[0].text
  RUBY

  # Two cursors initially alias the same temporary. Moving one onto an
  # older node must not change the other. On the zero-trip path a newer
  # allocation in the same pool must survive the temporary's release.
  compare.call([%w[Node]], <<~'RUBY')
    class Node
      attr_accessor :n, :tail
      def initialize(n)
        @n = n
        @tail = nil
      end
    end
    def link(root, count)
      head = Node.new(7)
      a = head
      b = head
      i = 0
      while i < count
        a.tail = root
        a = root
        i += 1
      end
      b.n += 1
      root.n += head.n
      return b.tail if count > 0
      root.tail = Node.new(head.n)
      root.tail
    end
    root = Node.new(1)
    saved = link(root, 0)
    puts link(root, 2).n
    puts saved.n
    puts root.tail.n
  RUBY

  # The writer receives a possible alias, and a custom method publishes
  # its receiver. Neither may be mistaken for a simple field borrow.
  compare.call([], <<~'RUBY')
    class Node
      attr_accessor :n, :tail
      def initialize(n)
        @n = n
        @tail = nil
      end
      def save_to(other)
        other.tail = self
      end
    end
    def attach(root, n)
      head = Node.new(n)
      copy = head
      selected = root.tail
      selected = copy if n > 0
      root.tail = selected
      n
    end
    def save(root)
      head = Node.new(42)
      copy = head
      copy.save_to(root)
      0
    end
    root = Node.new(1)
    attach(root, 2)
    kept = root.tail
    save(root)
    puts kept.n
    puts root.tail.n
  RUBY

  # The prefix, last iteration and zero-trip result must all remain live.
  # The inner list-building loop carries a handle; only the outer loop may
  # reclaim the list, after proving that head is killed on every entry.
  compare.call([%w[Tree], %w[Link]], <<~'RUBY')
    Tree = Struct.new(:value, :left, :right)
    def build(depth, n)
      if depth == 0
        Tree.new(n, nil, nil)
      else
        Tree.new(n, build(depth - 1, n + 1), build(depth - 1, n + 2))
      end
    end
    def batch(count)
      tree = build(1, -10)
      original = tree
      i = 0
      while i < count
        tree = build(3, i)
        tree.left.value = i * 2
        i += 1
      end
      puts original.left.value
      tree
    end
    puts batch(0).right.value
    puts batch(5).left.value

    Link = Struct.new(:value, :tail)
    head = nil
    round = 0
    while round < 4
      head = nil
      i = 0
      while i < 6
        head = Link.new(i + round, head)
        i += 1
      end
      round += 1
    end
    puts head.tail.tail.value
  RUBY

  # Mutation through a helper links each new node to an old object. This
  # blocks the node pool but not an independent pool in the very same loop.
  compare.call([%w[Ticket]], <<~'RUBY')
    Node = Struct.new(:value, :tail)
    Ticket = Struct.new(:number)
    def attach(root, n)
      root.tail = Node.new(n, root.tail)
    end
    root = Node.new(-1, nil)
    i = 0
    while i < 4
      fresh = Ticket.new(i + 10)
      attach(root, fresh.number)
      i += 1
    end
    puts root.tail.value
    puts root.tail.tail.tail.value

    keep = Ticket.new(-1)
    i = 0
    while i < 4
      if i == 0
        keep = Ticket.new(i)
      end
      Ticket.new(i + 10)
      i += 1
    end
    puts keep.number
    i = 0
    while i < 4
      break if i == 2
      keep = Ticket.new(i)
      i += 1
    end
    puts keep.number
  RUBY

  # A fresh parent can keep a scratch child for one iteration. A read-only
  # reference to the same class on an older object is unaffected.
  compare.call([%w[Point Pair]], <<~'RUBY')
    Point = Struct.new(:x)
    Pair = Struct.new(:point)
    class Scene
      attr_reader :origin
      def initialize
        @origin = Point.new(91)
      end
    end
    scene = Scene.new
    5.times do |i|
      point = Point.new(i)
      pair = Pair.new(point)
      pair.point = Point.new(i + 1)
      puts pair.point.x + scene.origin.x
    end
    puts scene.origin.x
  RUBY

  # Old receiver -> immutable field -> mutable field -> fresh parent ->
  # child. A write in a helper must keep both new handles alive.
  compare.call([], <<~'RUBY')
    Leaf = Struct.new(:n)
    Tree = Struct.new(:leaf)
    Slot = Struct.new(:tree)
    Root = Struct.new(:slot)
    def publish(root, tree)
      root.slot.tree = tree
    end
    root = Root.new(Slot.new(Tree.new(Leaf.new(-1))))
    5.times do |i|
      tree = Tree.new(Leaf.new(i))
      publish(root, tree) if i == 1
    end
    puts root.slot.tree.leaf.n
  RUBY

  # Neither of these pools is isolated: an older object of another class
  # or an array could retain a handle even with no loop-carried local.
  compare.call([], <<~'RUBY')
    Item = Struct.new(:value)
    Box = Struct.new(:item)
    Key = Struct.new(:value)
    box = Box.new(Item.new(-1))
    keys = []
    i = 0
    while i < 4
      item = Item.new(i)
      if i == 0
        box.item = item
      end
      keys << Key.new(i)
      i += 1
    end
    puts box.item.value
    puts keys[0].value
    puts keys[2].value
  RUBY
end
