# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-core') do |dir|
  file = File.join(dir, 'core.rb')
  File.write(file, <<~'RUBY')
    class Step
      def initialize(x); @x = x; end
      def first; @x; end
      def gcd(x); @x + x; end
    end
    p Step.new(6).gcd(3), Step.new(7).first
    a = [3, nil, 1, 2]
    a.shift
    a[15] = 7
    a[9] = 2
    p a.take(20), a.first, a.last, a.first(2), a.last(4), a.drop(2)
    p a.at(-1), a.at(-17), a.at(18), a.compact, a.reverse
    b = a.reverse
    b[0] = 0
    c = a.last(8)
    c[0] = 12
    p a, b, c
    p [].first, [].last, [].compact, [nil].reverse
    values = Array.new(100000)
    values[99999] = 7
    values[90] = 5
    p values.last(2), values.take(2), values.drop(99998), values.compact
    p 'é'.ascii_only?, 'abc'.ascii_only?, ''.empty?, 'a'.empty?
    buf = +''
    p buf.empty?, buf.ascii_only?
    buf << 'あ'
    p buf.empty?, buf.ascii_only?
    p '漢é𐀀'.reverse, '微笑'.delete_prefix('微'), '微笑'.delete_suffix('笑')
    p 'ab'.end_with?(''), 'ab'.delete_prefix('abc'), 'ab'.delete_suffix('')
    p (-12).gcd(8), (-12).lcm(8), 0.lcm(0), 32.gcd(-9223372036854775808)
    p 0.digits, 255.digits(16), 723.digits(2)
    p (-5).div(2), (-5).remainder(2), 7.div(-3.0), (-9223372036854775808).remainder(-1)
    p (-3.5).floor, (-3.5).ceil, (-3.5).truncate, (-3.5).abs
    p (-2).next, 4.pred, (-2).abs, 0.zero?, 0.0.negative?, 0.01.positive?
    p (-1).bit_length, (-256).bit_length, (-4)[100], 7[-1], 4[2]
    p (-1).allbits?(15), 4.anybits?(2), 8.nobits?(7)
    x = 2 ** 1000
    y = -(1 << 1000)
    p x.even?, y.pred.odd?, (x + 1).odd?, y.negative?, y.abs == x
    p y.bit_length, (y - 1).bit_length, x.bit_length, x.succ, x.pred
    p x[999], x[1000], y[1100], y[-1], y.floor, x.ceil, y.truncate
    p x.div(-3), y.remainder(3), 21.div(y), 21.remainder(y), (2**100).is_a?(Integer)
    p [7, 9][x + 1 + y]
    delta = 1
    stride = x - x + 1
    p [7, 9][stride + delta - 1]
    stride = x - x + 9223372036854775807
    p [7, 9][stride + delta - stride]
    p 99.gcd(9999**99), (9999**99).lcm(99), x.allbits?(x), x.nobits?(1), x.anybits?(x)
    p 2 < x, x > 2, -5 > y, y < 0, y == 0, 42 != x
    5.times do |i|
      p (x - x + i) == 3, 2 >= (x - x + i)
    end
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  # These cases cannot produce a native value. Preserve earlier output
  # rather than wrapping the unsigned magnitude or allocating huge integers.
  exe = File.join(dir, 'errors')
  File.write(file, <<~'RUBY')
    mode = ARGV[0].to_i
    puts 42
    if mode == 0
      p (-9223372036854775808).gcd(0)
    elsif mode == 1
      p [1].last(-1)
    elsif mode == 2
      p 10.digits(1)
    elsif mode == 3
      p 1 << 1000000000
    else
      p 2 ** 1000000000
    end
  RUBY
  output, status = Open3.capture2e(hgb, file, '-o', exe)
  raise output unless status.success?
  5.times do |mode|
    out, err, status = Open3.capture3(exe, mode.to_s)
    raise "mode #{mode}: #{out}#{err}" if status.success? || out != "42\n" || !err.include?('blood trap')
  end

  ['[].at', '42.gcd', '2.lcm(1, 2)', '3.digits(2, 4)', '4.pred(2)', '2.gcd(4.0)',
   '4.take(2)', '1.reverse', '1.end_with?(1)', '[].first(n: 3)'].each do |bad|
    File.write(file, bad)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "accepted #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end
end
