# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-visitors') do |dir|
  file = File.join(dir, 'visitor.rb')
  compare = lambda do |source, modes = [%w[--passes none], %w[--passes all]]|
    File.write(file, source)
    modes.each do |args|
      out, status = Open3.capture2e(hgb, '--diff', file, *args)
      raise "#{args.join(' ')}: #{out}" unless status.success? && out.include?('native output matches CRuby')
    end
  end

  tree = <<~'RUBY'
    class Leaf
      attr_reader :key
      def initialize(key); @key = key; end
    end
    class Pair
      attr_reader :left, :right
      def initialize(a, b); @left = a; @right = b; end
    end
    class Total
      def initialize(env); @env = env; end
      def score(item)
        case item
        when Pair then score(item.left) + score(item.right)
        when Leaf then @env[item.key]
        else 0
        end
      end
    end
    def repeated(total, root)
      scores = {'a' => total.score(root), 'b' => total.score(root)}
      scores['a'] + scores['b']
    end
    shared = Pair.new(Leaf.new('a'), nil)
    root = Pair.new(shared, Pair.new(shared, Leaf.new('b')))
    env = {'a' => 10, 'b' => 2}
    one = Total.new(env)
    two = Total.new({'a' => -8, 'b' => 7})
    3.times do
      puts one.score(root)
      puts one.score(root)
      puts two.score(root)
      puts repeated(two, root)
    end
  RUBY
  compare.call(tree)
  compare.call(tree + <<~'RUBY')
    p env.length
    p env['missing']
    env['a'] = -100
    puts one.score(root)
    env['b'] = 3
    env['c'] = nil
    p env.length
    p env['c']
    puts one.score(root)
  RUBY
  # Mixed widths and zero-field objects must have unique identities. Visit
  # sparse positions first, then fill the gaps and change cache owners.
  compare.call(<<~'RUBY')
    class Empty
      def initialize; end
    end
    class Leaf
      attr_reader :value
      def initialize(value); @value = value; end
    end
    class Link
      attr_reader :value
      def initialize(child, label); @label = label; @value = child; end
    end
    class Reader
      def initialize(fallback); @fallback = fallback; end
      def read(x)
        case x
        when Leaf then x.value
        when Link then read(x.value)
        when Empty then @fallback
        else nil
        end
      end
    end
    a = Empty.new
    b = Empty.new
    p a == a
    p a == b
    one = Reader.new(1)
    two = Reader.new(2)
    nodes = Array.new(257) { |i| Link.new(Leaf.new(i), i) }
    p one.read(nodes[256])
    p one.read(nodes[0])
    p one.read(nodes[128])
    p one.read(nodes[256])
    p one.read(Leaf.new(-9223372036854775808))
    p one.read(Leaf.new(9223372036854775807))
    missing = Link.new(Leaf.new(nil), 0)
    p one.read(missing)
    p one.read(missing)
    p one.read(a)
    p two.read(a)
    p one.read(a)
  RUBY
  compare.call(<<~'RUBY')
    class Factory
      def build(x); Word.new(x); end
    end
    class Word
      attr_accessor :s
      def initialize(s); @s = s; end
      def first; @s; end
    end
    def element(item)
      if item.is_a?(Word)
        return item.first
      end
      fallback(item)
    end
    def fallback(x)
      if x == nil
        return 'nil'
      end
      x.to_s
    end
    items = []
    word = Factory.new.build('first')
    items.push(word)
    items.push(nil)
    items.push(5)
    word.s = 'changed'
    items.each { |item| puts element(item) }
  RUBY
  compare.call(<<~'RUBY', [%w[--passes none], %w[--passes arena --limit 2], %w[--passes all]])
    class Box
      attr_accessor :item
      def initialize(item); @item = item; end
    end

    def walk(n, parent, key, other)
      frame = {}
      frame[key] = n
      frame[other] = parent[key]
      if n == 0
        return frame[other]
      end
      a = walk(n - 1, frame, key, other)
      b = walk(n - 1, frame, key, other)
      a + b + frame[key] + frame[other]
    end

    def export(parent, key, n)
      child = {'v' => n, 'next' => n + 1}
      install(parent, key, child)
      nil
    end

    def install(parent, key, child)
      scratch = {'tmp' => 4}
      parent[key] = child
      scratch.length
    end

    def extend_parent(parent)
      local = {'a' => 2, 'b' => 3}
      parent['second'] = local['b']
      local.length
    end

    def save(box, value)
      box.item = value
      nil
    end

    def keep(mode, box, items)
      frame = {'v' => mode, 'next' => mode + 1}
      if mode == 0
        return frame
      end
      if mode == 1
        save(box, frame)
        return
      end
      if mode == 2
        items.push(frame)
        return
      end
      if mode == 3
        items[1] = frame
        return
      end
      if mode == 4
        return Box.new(frame)
      end
      if mode == 5
        return [frame]
      end
      if mode == 6
        return Array.new(2) { |i| frame }
      end
      {'child' => frame}
    end

    root = {'first' => 8}
    p walk(8, root, 'first', 'second')
    extend_parent(root)
    p root['second']
    export(root, 'first', 31)
    export(root, 'second', 41)
    box = Box.new(nil)
    p box.is_a?(Box)
    items = []
    direct = keep(0, box, items)
    keep(1, box, items)
    keep(2, box, items)
    keep(3, box, items)
    wrapped = keep(4, box, items)
    literal = keep(5, box, items)
    generated = keep(6, box, items)
    nested = keep(7, box, items)
    p root['first']['next']
    p root['second']['next']
    p direct['next']
    p box.item['next']
    p items[0]['next']
    p items[1]['next']
    p wrapped.item['next']
    p literal[0]['next']
    p generated[1]['next']
    p nested['child']['next']
  RUBY

  compare.call(<<~'RUBY', [%w[--passes none], %w[--passes arena --limit 1], %w[--passes all]])
    class Holder
      attr_reader :root
      def initialize(root); @root = root; end
    end

    def publish(root, value)
      child = {'first' => value, 'second' => value + 1}
      relay(root, child)
      tail = {'first' => value + 2, 'second' => value + 3}
      child['tail'] = tail
      nil
    end

    def relay(root, child)
      if child == nil
        return {}
      end
      root['child'] = child
      nil
    end

    holder = Holder.new({'child' => nil})
    p holder.is_a?(Holder)
    publish(holder.root, 10)
    publish({'child' => nil}, 20)
    p holder.root['child']['second']
    p holder.root['child']['tail']['second']
  RUBY

  compare.call(<<~'RUBY', [%w[--passes none], %w[--passes dispatch --limit 1], %w[--passes dispatch], %w[--passes all]])
    class First
      attr_accessor :value
      def initialize(n); @value = n; end
      def score(a, b); @value + a - b; end
    end
    class Second
      def value; 20; end
      def score(a, b); a + b; end
    end
    class Third
      def value; 30; end
      def score(a, b); a * b; end
    end
    def tick(n)
      puts n
      n
    end
    def visit(x)
      case x
      when First then x.score(tick(5), tick(2))
      when Second, Third then x.score(3, 4)
      else 0
      end
    end
    def update(x)
      if x.is_a?(First)
        return x.value = tick(x.value + 1)
      end
      0
    end
    def replace(x, other)
      if x.is_a?(First)
        puts x.value
        x = other
        return x.value
      end
      x.value
    end
    def carry(x, other)
      if x.is_a?(First)
        i = 0
        while i < 2
          puts x.value
          x = other
          i += 1
        end
        return x.value
      end
      0
    end
    def mixed(x, other)
      if x.is_a?(First) || other.is_a?(Second)
        return x.value
      end
      0
    end
    one = First.new(10)
    two = Second.new
    three = Third.new
    puts visit(one)
    puts visit(two)
    puts visit(three)
    puts visit(nil)
    puts visit(5)
    puts update(one)
    puts replace(one, two)
    puts replace(three, two)
    puts carry(one, three)
    puts mixed(three, two)
  RUBY

  File.write(file, "#{tree}puts root.unknown\n")
  _, err, status = Open3.capture3(hgb, '--check', file)
  raise 'accepted missing method' unless !status.success? && err.include?('unknown')
end
