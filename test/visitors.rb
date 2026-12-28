# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-visitors') do |dir|
  file = File.join(dir, 'visitor.rb')
  compare = lambda do |source|
    File.write(file, source)
    %w[none all].each do |passes|
      out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
      raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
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
    shared = Pair.new(Leaf.new('a'), nil)
    root = Pair.new(shared, Pair.new(shared, Leaf.new('b')))
    env = {'a' => 10, 'b' => 2}
    one = Total.new(env)
    two = Total.new({'a' => -8, 'b' => 7})
    3.times do
      puts one.score(root)
      puts one.score(root)
      puts two.score(root)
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
  File.write(file, "#{tree}puts root.unknown\n")
  _, err, status = Open3.capture3(hgb, '--check', file)
  raise 'accepted missing method' unless !status.success? && err.include?('unknown')
end
