# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-numeric') do |dir|
  source = File.join(dir, 'numeric.rb')
  exe = File.join(dir, 'numeric')
  compile = lambda do |code|
    File.write(source, code)
    output, status = Open3.capture2e(hgb, source, '-o', exe)
    raise output unless status.success?
  end
  compare = lambda do |*args, valid: true|
    expected, error, ruby = Open3.capture3('ruby', '--disable-gems', source, *args)
    actual, err, native = Open3.capture3(exe, *args)
    unless ruby.success? == valid && native.success? == valid && actual == expected
      raise "#{args.inspect}: native #{actual.inspect} #{err} vs Ruby #{expected.inspect} #{error}"
    end
  end
  trap = lambda do |arg|
    out, err, status = Open3.capture3(exe, arg)
    raise "missing i64 range check at #{arg}: #{out}#{err}" if status.success? || !out.empty?
  end

  compile.call(<<~'RUBY')
    class Samples
      attr_reader :data
      def initialize(n)
        @data = Array.new(n) { |i| i * 0.25 }
      end
    end

    def sum(samples)
      total = 0.0
      i = 0
      while i < samples.data.length
        total += samples.data[i]
        i += 1
      end
      total
    end

    def group(samples, bucket)
      totals = Array.new(2, 0.0)
      counts = Array.new(2, 0)
      i = 0
      while i < samples.data.length
        counts[i % 2] += 1
        totals[i % 2] += samples.data[i]
        i += 1
      end
      [counts[bucket], totals[bucket]]
    end

    samples = Samples.new(8)
    p sum(samples)
    p sum(Samples.new(4))
    p group(samples, 0)
    p group(Samples.new(6), 1)
    puts (7 / 2).to_f + 0.25
    puts 7 / 2.0
    puts (-2.875).to_i
    puts 2.875.to_i
    puts Math.sqrt(2)
    puts Math.sqrt(-0.0)
    puts (Math.sin(1.25) * 1000).to_i
    puts (Math.cos(2.5) * 1000).to_i
    puts 2.0 ** (0.0 - 3.0)
    puts (-2.0) ** 3.0
    p -0.0
    p 0.1 + 0.2
    p 0.0001
    p 0.00001
    p 1000000000000000.0
    p -12500000000000000.0
    p 1.0 / 0.0
    p -1.0 / 0.0
    p 0.0 / 0.0
    p 9007199254740993 == 9007199254740992.0
    p 9007199254740992.0 < 9007199254740993
    p (-1.5) < -1
    p 0 == (0.0 / 0.0)
    p [nil, 1.5]
    p [1.5, 2.75]
    p [1, nil, 3]
    p 1.25e2
    p -3.0e-3
    p 2.0 ** 3.0 ** 2.0
    a = [1.5, 2.0]
    b = a.dup
    a << 3.5
    a[-1] *= 2
    p a
    p b
    puts Array.new(3, 1.25)
    puts 0.5 ** 1074.0
    puts 0.5 ** 1075.0
    puts 0.5 ** 1500.0
    puts 0.999 ** 10000.0
    puts 1.0 ** 10000.0
    def append_float(a)
      a << 4.0
      1.5
    end
    c = Array.new(2, 3.0)
    c[-1] += append_float(c)
    p c
    d = Array.new(3, 2.0)
    d[-2] += 1
    d[3] = 5.0
    puts d.length
    puts d[1]
    puts d[-1]
    def sample(log)
      log[0] += 1
      2.5
    end
    log = [0]
    visible = 0.0
    ignored = 0.0
    shadow = 0.0
    i = 0
    while i < 5
      x = i.to_f
      wave = Math.sin(x)
      ignored += wave
      shadow += sample(log)
      visible += x
      i += 1
    end
    puts "#{visible}"
    puts log
  RUBY
  compare.call

  compile.call(<<~'RUBY')
    def fallback(calls)
      calls[0] += 1
      12
    end
    calls = [0]
    puts Integer(ARGV[0] || fallback(calls))
    puts calls[0]
    puts Integer(ARGV[-1] || -7)
  RUBY
  compare.call
  compare.call("\v+0Xf_F\r", '-0b11_01')
  compare.call('0D08', '07_1')
  compare.call('0o17', '0_1')
  compare.call('-9223372036854775808', '9223372036854775807')
  ['', '  ', '0x', '0x-1', '08', '1__0', '1_', '_1', '+', '12z', '1.5'].each { |s| compare.call(s, valid: false) }
  trap.call('9223372036854775808')
  trap.call('-0x8000000000000001')

  compile.call(<<~'RUBY')
    n = ARGV[0].to_i
    if n == 0
      puts (0.0 / n).to_i
    elsif n == -1
      unused = Math.sqrt(n)
      puts 1
    else
      puts (n.to_f * 2.0).to_i
    end
  RUBY
  compare.call('0', valid: false)
  compare.call('-1', valid: false)
  compare.call((-(1 << 62)).to_s)
  trap.call((1 << 62).to_s)

  compile.call(<<~'RUBY')
    require 'json'
    text = ARGV[0]
    puts JSON.parse(text).size
    puts JSON.parse('[[],{}]').length
  RUBY
  [
    '[]', '{}', ' [1, [false, null, {"s":"],}"}], true, -12.5e3] ',
    '{"one":{"two":[{},{}]},"three":null}', '{"a":1,"\u0061":2}',
    '"café\uD834\uDD1E"', '[' * 100 + '1' + ']' * 100, '[' * 101 + ']' * 101, '-53', (1 << 96).to_s
  ].each { |json| compare.call(json) }
  [
    '', '[1,]', '{"a":[1,]}', '[1]false', '{"a":01}', '"\uD800"',
    '[' * 101 + '1' + ']' * 101, '[' * 102 + ']' * 102, 'null', 'true', '1.0'
  ].each { |json| compare.call(json, valid: false) }
end
