# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-modules') do |dir|
  source = File.join(dir, 'modules.rb')
  File.write(source, <<~'RUBY')
    STEP = 100
    module Counter
      STEP = 4
      def self.bump(x) = x + STEP
      START = STEP + 3
      def self.apply!(values)
        values[-1] = bump(values[0])
        values
      end
      def self.lookup(keys, name)
        return keys[name] if keys.key?(name)
        return name.to_i if name != ""
        raise ArgumentError, "missing name"
      end
      def self.label(n)
        raise "negative #{n}" if n < 0
        return "valid #{n}" if n > 0
        raise "zero"
      end
    end

    module Other
      STEP = 2
      def self.bump(x) = x - STEP
    end

    class Grid
      def initialize(n)
        @rows = Array.new(n) { |i| Array.new(n, i) }
        @rows[-1][0] = Counter::START
        @rows[0][-1] += 8
      end
      def show
        puts @rows[0].inspect
        puts @rows[1].map { |x| Other.bump(x) }.inspect
        puts @rows[-1].inspect
      end
    end

    puts STEP
    Grid.new(3).show
    values = [2, nil, 9]
    puts Counter.apply!(values).inspect
    puts values.map { _1 }.inspect
    rows = Array.new(2, values)
    rows[1][0] = 23
    rows[0][8] = 11
    puts rows[1].inspect
    rows[3] = [9, 6]
    puts rows[2].inspect
    puts rows[3].map { |item| Counter.bump(item) }.inspect
    more = [[1], [2]]
    more[0][0] = 42
    more[Counter.lookup({}, "")][0] = 9 if false
    puts more[0][0]
    puts more[1][0]
    table = {}
    table["name"] = 17
    puts Counter.lookup(table, "name")
    puts Counter.lookup(table, "42")
    mode = ARGV[0].to_i
    puts Counter.lookup(table, "") if mode == 2
    puts Counter.label(mode)
  RUBY

  %w[none all].each do |passes|
    exe = File.join(dir, passes)
    output, status = Open3.capture2e(hgb, source, '--passes', passes, '-o', exe)
    raise output unless status.success?

    { 1 => nil, -1 => 'negative -1', 0 => 'zero', 2 => 'missing name' }.each do |mode, error|
      expected, ruby_err, ruby = Open3.capture3('ruby', '--disable-gems', source, mode.to_s)
      raise ruby_err unless ruby.success? == error.nil?
      actual, err, native = Open3.capture3({ 'PATH' => '' }, exe, mode.to_s)
      next if native.success? == ruby.success? && actual == expected && (error ? err.include?(error) : err.empty?)

      raise "#{passes} mode #{mode}: #{actual.inspect} != #{expected.inspect}\n#{err}"
    end
  end
end
