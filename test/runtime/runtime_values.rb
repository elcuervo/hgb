# frozen_string_literal: true

require 'open3'
require 'rbconfig'
require 'tmpdir'

hgb = File.expand_path(ARGV.fetch(0))
Dir.mktmpdir do |dir|
  # Each line runs once in the same session, even after an evaluation error.
  session = <<~'RUBY'
    n = 20
    n += 1
    def twice(value)
      value * 2
    end
    puts twice(n)
  RUBY
  expected, errors, status = Open3.capture3(RbConfig.ruby, stdin_data: session)
  abort "CRuby failed: #{errors}" unless status.success?
  input = session + "missing_hirb_method()\ntwice(n)\n_ + 1\n:reset\ntwice(1)\n6 * 7\nexit\nputs 0\n"
  out, errors, status = Open3.capture3({ 'PATH' => '' }, hgb, 'hirb', stdin_data: input)
  abort "hirb failed: #{errors}" unless status.success?
  abort "hirb replayed or lost output: #{out.inspect}" unless out.lines.reject { |line| line.start_with?('=> ') }.join == expected
  abort "hirb lost state or failed to reset: #{out.inspect}" unless out.lines.last(3) == ["=> 42\n", "=> 43\n", "=> 42\n"]
  abort "missing hirb diagnostics: #{errors}" unless errors.include?('missing_hirb_method') && errors.include?('twice')

  script = File.join(dir, 'values.rb')
  run = lambda do |source|
    File.write(script, source)
    Open3.capture3({ 'PATH' => '' }, hgb, 'run', script, '--runtime', 'blood')
  end
  compare = lambda do |source|
    actual, errors, status = run.call(source)
    abort "Blood failed: #{errors}" unless status.success?
    expected, errors, status = Open3.capture3(RbConfig.ruby, script)
    abort "CRuby failed: #{errors}" unless status.success?
    abort "expected #{expected.inspect}, got #{actual.inspect}" unless actual == expected
  end

  compare.call <<~'RUBY'
    puts 13.divmod(4).join(','), (-13).divmod(4).join(',')
    x = -13
    puts x.divmod(4).join(','), [1, 2].to_a.size
  RUBY

  compare.call <<~'RUBY'
    def line(value)
      prefix + value
    end
    class Record
      def prefix
        'row:'
      end
      def output
        line('one')
      end
    end
    puts Record.new.output
    headers = {'type' => 'text'}
    puts headers.delete('type'), headers.delete('type').nil?, headers.size
    pieces = ['a', 'bb', 'ccc']
    parts = pieces.dup
    puts parts.shift, parts.map(&:bytesize).reduce(0, :+), pieces.length
    puts [].shift.nil?
  RUBY

  compare.call <<~'RUBY'
    class Label
      def inspect
        'custom'
      end
    end
    puts Label.new.inspect
    puts /a/.respond_to?(:to_s), 'x'.respond_to?(:rjust), 2.respond_to?('between?')
    h = {a: 1, b: 2, c: 3}
    puts h.respond_to?(:delete)
    h.each do |k, v|
      h.delete(:b)
      h[:c] = 9
      puts v
    end
    probe = lambda do
      begin
        while true
          raise 'failed'
        end
      rescue StandardError
        next 7
      end
    end
    puts probe.call
    def guarded(log)
      raise 'initial'
    rescue => e
      log << e.message
      raise 'replacement'
    rescue StandardError
      log << 'wrong'
    ensure
      log << 'cleanup'
    end
    events = []
    begin
      guarded(events)
    rescue => error
      events << error.message
    end
    puts events.inspect
  RUBY

  {
    "while true\n  puts 'wrong'\n  return\nend if false" => 'unsupported expression after end',
    "value = lambda do\n  7\nend.call" => 'unsupported expression after end',
    "def invoke(&f)\n  f.call\nend\ndef run\n  invoke { return 7 }\n  9\nend\nputs run" => 'nonlocal return',
    "def invoke(&f)\n  f.call\nend\ndef run\n  invoke do\n    return 7\n  end\nend\nputs run" => 'nonlocal return'
  }.each do |source, reason|
    out, errors, status = run.call(source)
    abort "expected #{reason}: #{out} #{errors}" unless !status.success? && out.empty? && errors.include?(reason)
  end

  compare.call <<~'RUBY'
    f = lambda do
      values = [1, 2].map do |x|
        next x * 2
      end
      seen = []
      values.each do |x|
        values << 6 if x == 2
        next if x == 2
        seen << x
      end
      [9, values, seen]
    end
    puts f.call.inspect
    find = lambda do
      [1, 2].each do |x|
        return x if x == 2
      end
      9
    end
    puts find.call
    first = lambda do
      while true
        return 7
      end
      9
    end
    second = lambda do
      i = 0
      until i == 3
        i += 1
        next if i == 1
        return i
      end
      9
    end
    puts first.call, second.call
    def probe(&action)
      inline = [1].map { |item| block_given? }
      total = [1].sum { |item| block_given? ? 1 : 0 }
      multiline = [1].map do |item|
        block_given?
      end
      [inline, multiline, total]
    end
    with_block = probe { 7 }
    puts with_block.inspect, probe.inspect
  RUBY

  compare.call <<~'RUBY'
    module Fallback
      def value; 8; end
    end
    class Box
      include Fallback
      attr_accessor :label
      def value
        @value ||= super
      end
      def read(log)
        return [label, value]
      ensure
        log << 'closed'
      end
    end
    b = Box.new
    prefix = 'o'
    b.label = lambda { |suffix| prefix + suffix }
    b.label = b.label.call('k')
    log = []
    text, number = b.read(log)
    puts [text, number, *log].inspect
    puts [[text, number]] == [['ok', 8]]
    puts [[text, 9]] == [['ok', 8]]
    puts nil&.between?(1 / 0, 5) ? 'bad' : 'skipped'
    puts (true ? 1 : 1 / 0)
    puts /ab+c/.match?('abbc')
    puts %r{\A/(\w+)/(\d+)\z}.match('/items/17')[2]
    puts Integer(' +1_2 ', 10, exception: false)
    puts Integer('2x', 10, exception: false).nil?
    puts Integer(nil, 10, exception: false).nil?
    puts [1, 3, 5].sum { |n| n * n }
    begin
      raise 'failed'
    rescue => error
      puts error.message
    end
  RUBY

  compare.call <<~'RUBY'
    version = '1.1.1'
    same = version
    version.freeze
    puts same.to_s.frozen?
    puts version.split('.').map{|s| s.rjust(2, '0')}.join.freeze
    prefix = 'x'
    s = 'outer'
    puts 'a::b::::c::'.split('::').map { |s| prefix + s }.join('|')
    puts s
    puts '  a   b  '.split.join(':')
    puts 'éa'.split('').join(':')
    puts 'é'.rjust(4, 'ab'), 'xyz'.rjust(2), 'a'.rjust(3)
    puts [].map { |item| missing(item) }.length
  RUBY

  compare.call <<~'RUBY'
    a = Array.new
    puts(a.first == nil, a.last == nil, a.pop == nil)
    a << 3 * 4 + 2 << 1
    puts a.push(7, 8).join(':')
    a[-4] = 23
    a[-1] <<= 1
    a[6] = 5
    puts(a.first, a.last, a[4] == nil, a.length, a[-8] == nil)
    puts a.first(2).join(':')
    puts a.last(2).join(':')
    puts a.pop(3).join(':')
    puts(a.pop, a.length)
    puts a.pop(99).join(':')
    puts a.empty?
    puts [].any?, [nil, false].any?, [false, 0].any?, [nil, ''].any?, [[]].any?
    b = Array.new(2, [])
    b[1] << 42
    puts b[0].first
    puts Array.new(3).join(':')
    c = Array.new(b)
    c[0] = 5
    puts b[0].first
    puts c.first
    puts c.is_a?(Array)
    puts c.freeze.frozen?
  RUBY

  compare.call <<~'RUBY'
    class Recorder
      class << self
        def create(&block)
          Recorder.new
        end
      end
      def initialize
        @values = [9]
        @calls = 0
      end
      def values
        @calls += 1
        @values
      end
      def index
        @calls *= 2
        0
      end
      def rhs
        @calls += 3
        @values[0] = 100
        @values << 11
        4
      end
      def report
        puts @calls
        puts @values.join(':')
      end
    end
    r = Recorder.create
    r.values[r.index] += r.rhs
    r.report
    r.values[r.index] = r.rhs
    r.report
    h = {n: 6}
    h[:n] ^= 3
    puts h[:n]
  RUBY

  compare.call <<~'RUBY'
    puts(-7 / 3, 7 / -3, -7 / -3, -7 % 3, 7 % -3)
    puts(-0x8000_0000_0000_0000 % -1, -9223372036854775808 / 2)
    puts(0b1_011 ^ 0x7 | 0B11 & 0XF, ~0xff, -1 << 63, -5 >> 99)
    puts(3 << 2 + 1, -5 << -1, 2 >> -3, 1 << -9223372036854775808)
    puts(3 | 1 ^ 2, 3 ^ 4 & 3, 7 & 1 << 2, 16 >> 1 + 1 == 4)
    puts(-2 ** 2, ~2 ** 2)
    x = -17
    x /= 3
    x %= 7
    x |= 12
    x ^= 9
    x &= 6
    x <<= 3
    x >>= 1
    puts x
    puts(false && (1 / 0), true || (1 / 0))
  RUBY

  compare.call <<~'RUBY'
    class Base
      def cost
        10
      end
    end
    class Small < Base; end
    class Large < Base
      def cost
        super() + 2
      end
    end
    class Free
      def cost
        0
      end
      def self.cost
        5
      end
    end
    def quote(item)
      item.cost
    end
    items = [Base.new, Small.new, Large.new, Free.new, Free]
    items.each do |item|
      puts quote(item)
    end
    class Base
      def cost
        20
      end
    end
    items.each do |item|
      puts quote(item)
    end
  RUBY

  # Revisit the same call sites as the method tables change. In particular,
  # a miss for initialize or for method_defined? must not outlive a definition.
  compare.call <<~'RUBY'
    class Parent
      def self.price
        90
      end
    end
    class Product < Parent; end
    def build
      Product.new
    end
    def priced
      Product.method_defined?(:price)
    end
    def read(item)
      item.price
    end
    first = build
    puts priced
    puts read(Product)
    class Parent
      def initialize
        @price = 40
      end
      attr_reader :price
    end
    second = build
    puts priced
    puts(read(first) == nil, read(second), read(Product))
    class Product
      alias_method :original, :price
      def price
        super() + 2
      end
    end
    puts(read(second), second.original)
    class Parent
      def price
        80
      end
    end
    puts(read(second), second.original)
    class Product
      undef :price
    end
    puts priced
    class Product
      alias_method :price, :original
    end
    puts(priced, read(second))
  RUBY

  compare.call <<~'RUBY'
    module Initial
      def amount
        1
      end
    end
    class Source
      include Initial
      extend Initial
    end
    class View
      def self.read(item)
        item.amount
      end
    end
    module Override
      def amount
        2
      end
      def self.included(base)
        puts View.read(base.new)
      end
      def self.extended(base)
        puts View.read(base)
      end
    end
    item = Source.new
    puts(View.read(item), View.read(Source))
    class Source
      include Override
      extend Override
    end
    puts(View.read(item), View.read(Source))
    module Override
      def amount
        3
      end
    end
    puts(View.read(item), View.read(Source))
  RUBY

  # Argument evaluation can replace a method already found on the receiver.
  compare.call <<~'RUBY'
    class Order
      def total(n)
        n + 1
      end
      def quantity(change)
        if change
          def total(n)
            n * 3
          end
        end
        4
      end
    end
    def quote(order, change)
      order.total(order.quantity(change))
    end
    order = Order.new
    puts(quote(order, false), quote(order, true), quote(order, false))
  RUBY

  compare.call <<~'RUBY'
    def update(values, passes)
      total = 0
      while passes > 0
        i = 0
        while i < values.length
          values[i] = values[i] + i
          total += values[i]
          values[i] ^= i & 3
          i += 1
        end
        passes -= 1
      end
      total
    end
    values = []
    i = 0
    while i < 128
      values << i * 3 + 1
      i += 1
    end
    puts update(values, 6)
    puts values[0]
    puts values[-1]
  RUBY

  {
    'a = [1].freeze' => ['a << 3', 'a.push(4)', 'a.pop', 'a[0] = 2', 'a[-1] += 1'],
    'a = [].freeze' => ['a.pop', 'a.push', 'a[2] = 9']
  }.each do |setup, statements|
    statements.each do |statement|
      _, errors, status = run.call("#{setup}\n#{statement}\n")
      abort "#{statement}: #{errors}" if status.success? || !errors.include?('frozen Array')
    end
  end
  {
    'Array.new(-1)' => 'negative array size',
    '[0][-2] = 7' => 'index too small',
    '1 / 0' => 'division by zero',
    '1 % 0' => 'modulo by zero',
    '-9223372036854775808 / -1' => 'integer overflow',
    '1 << 63' => 'integer overflow',
    '2 >> -64' => 'integer overflow',
    'r = /ab+c' => 'unterminated regexp literal',
    'Integer("1__0", 10)' => 'invalid value for Integer',
    'Integer("9223372036854775808", 10, exception: false)' => 'integer overflow'
  }.each do |source, message|
    _, errors, status = run.call("#{source}\n")
    abort "#{source}: #{errors}" if status.success? || !errors.include?(message)
  end
end
