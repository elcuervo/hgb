# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)

Dir.mktmpdir('hgb-syntax') do |dir|
  source = File.join(dir, 'syntax.rb')
  File.write(source, <<~'RUBY')
    WIDTH = 1_0
    EXPECTED = 2 * WIDTH * WIDTH + 4 * WIDTH

    def ack m, n
      if m == 0 then return n + 1
      elsif n == 0 then
        return ack(m - 1, 1)
      else ack(m - 1, ack(m, n - 1))
      end
    end

    def tarai(x, y, z)
      if x <= y
      then y
      else tarai(tarai(x-1, y, z),
                 tarai(y-1, z, x),
                 tarai(z-1, x, y))
      end
    end

    def classify x
      if x < 0 then return -1 elsif x == 0 then return 0 end
      return 1 unless x > WIDTH
      2
    end

    def bound(a)
      a[0] += 1
      a[1]
    end

    def fill a, n
      n.times do |i|
        if i == 0
          a << 1
        elsif i < 3 then a << i
        else a << n
        end
        i += 10
      end
    end

    def swap_until(a, b)
      while a < b
        a, b = b, a
        putc 65
        return a if b < 2
      end
      b
    end
    p swap_until(1, 2)
    puts swap_until(4, 5)
    print 0b1111_1111.chr
    putc 256
    p 2.even? ? 2.succ : 4
    def expected; EXPECTED; end
    puts expected()
    puts ack(2, 4)
    puts tarai(6, 3, 0)
    puts -9_223_372_036_854_775_808
    puts 9_223_372_036_854_775_807
    4.times { |i| puts classify(i * i * i - 1) }
    i = 99
    scratch = 67
    seen = [0, 4]
    total = 0
    bound(seen).times do |i; scratch|
      scratch = i + 1
      seen[1] = 0
      2.times { |i| total += i + scratch; i = 50 }
      total += i
      i = 50
    end
    puts seen
    puts total
    puts i
    puts scratch
    a = []
    puts fill(a, 4)
    puts a
    0.times { raise "zero trip" }
    (-3).times do
      raise "negative trip"
    end
    unless a.length == 4
      raise "wrong length"
    else
      a[1] += 7 if total == 30
    end
    a[1] += 3 unless total == 30
    puts a[1]
    r = 2
    u = 5
    a = Array.new(10, 0)
    1_0.times do |i|
      1_0.times do |j|
        a[i] += j % u
      end
      a[i] += r
    end
    result = a[r]
    if result != 22
      raise "incorrect result"
    end
    raise "unexpected result: #{result}" unless result == 22
    puts result
  RUBY
  output, status = Open3.capture2e(hgb, '--diff', source)
  raise output unless status.success? && output.include?('native output matches CRuby')

  File.write(source, <<~'RUBY')
    def fallback(a)
      a[0] += 1
      34
    end
    calls = [0]
    puts (ARGV[0] || fallback(calls)).to_i
    puts calls[0]
    puts ARGV[-1].to_i
    puts (ARGV[-2] || -7).to_i
  RUBY
  exe = File.join(dir, 'arguments')
  output, status = Open3.capture2e(hgb, source, '-o', exe)
  raise output unless status.success?
  [[], ['  -1_2foo'], ['+3__4', ''], ['no digits', '42'], ['-9223372036854775808']].each do |args|
    expected, ruby = Open3.capture2e('ruby', '--disable-gems', source, *args)
    actual, native = Open3.capture2e(exe, *args)
    raise "#{args.inspect}: #{actual.inspect} != #{expected.inspect}" unless ruby.success? && native.success? && actual == expected
  end

  File.write(source, "puts 42\nraise 'guard failed' unless false\nputs 0\n")
  output, status = Open3.capture2e(hgb, source, '-o', exe)
  raise output unless status.success?
  out, err, status = Open3.capture3(exe)
  raise "guard: #{out}#{err}" if status.success? || out != "42\n" || !err.include?('guard failed')

  [
    'puts 1__0', 'puts 12_', 'puts 0_7', 'puts 9_223_372_036_854_775_808',
    'A = 1; A = 2', 'A = ARGV.length', 'A = true', 'A = 2; A += 1',
    'true.times { puts 1 }', '2.times', '2.times { |i, j| puts i }',
    '2.times { |i; i| puts i }', '2.times { puts _1 }', 'next',
    'break', 'def bad; 2.times { return 3 }; 4; end',
    '2.times do |i| puts i }', '2.times { |i| x = i }; puts x',
    'if false then x = 1 end; puts x',
    'unless true then puts 1 elsif false then puts 2 end',
    'def bad(x); if x then 1 end; end', 'def bad(x); raise "unsupported"; 1; end',
    'def bad(x); if x then return 1 if false; 2 end; 3; end',
    'puts (ARGV[0] || true).to_i', 'puts (ARGV[0] || 1)'
  ].each do |invalid|
    File.write(source, invalid)
    output, status = Open3.capture2e(hgb, '--check', source)
    raise "expected rejection: #{invalid}\n#{output}" unless status.exitstatus == 1 && output.include?("#{source}:1:")
  end
end
