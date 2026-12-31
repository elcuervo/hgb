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
    def more_core
      text = "\u{ 41 9879 10348 10ffff }"
      p text.ord, text.codepoints, text.chr, text.chop.codepoints, "\u{9879}".ord, ?Z.ord
      p "".chr, "".chomp, "".chop, "a\r\n\r\n".chop, "\r\n".chomp, "\r".chomp, "漢".chomp
      p "x\r\n\n\r\n".chomp(""), "y\r".chomp(""), "漢漢".chomp("漢"), "x\r".chomp(nil)
      p "a\r\n".chomp("\n"), "abc".chomp(""), "abc".chomp("bc"), "a".chomp("xyz")
      p "\x00\tabc\r\n".lstrip, "\v abc\0 ".rstrip, 'a'.instance_of?(String)
      print "漢字".chr
      print "".chr
      print 65.chr
      p 21.integer?, 3.25.integer?, (-3.25).to_int, (-4).magnitude, (-8).ord
      p 123.ceil(-2), (-123).floor(-2), (-123).truncate(-2), 55.truncate(-40), 1.floor(10)
      p (2 ** 90).ceil(-3), (-(2 ** 90)).floor(-2), (2 ** 90).truncate(-4), (2 ** 90).ord
      p [].min, [].max, [].minmax, [nil].minmax, [-2, 5, 5, 0].minmax
      items = [3, 2, 2, -1, 3]
      alias_items = items
      p items.uniq, items.sort, items.rotate(-7), [1].rotate, [].rotate(6)
      p items.equal?(alias_items), items.equal?(items.rotate(0)), items.sort!.equal?(items), alias_items
      p items.rotate!(2).equal?(items), alias_items, items.include?(9), items.index(2)
      nil
    end
    more_core()
    def sparse_copies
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
      values[50] = 7
      p values.index(7), values.index(nil), values.uniq, values.include?(nil), values.rotate(51).compact
      p a.uniq, a.rotate(-2), a.rotate(2), a.index(nil), a.index(2), a.index(42)
      nil
    end
    sparse_copies()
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

  File.write(file, <<~'RUBY')
    p 13.divmod(4), (-13).divmod(4), 13.divmod(4.0), 1.divmod(2.0), 200.divmod(2 ** 64)
    p (-1).size, 0.size, (256**7).size, (256**8).size, (256**20 - 1).size
    items = [1, 2]
    p items.to_a.equal?(items), (1..2).to_a, %w{a b c}.first, %w{a b c}.size
    p (%w{a b c})
    p (['a', 'a', 'b'].uniq)
    p (['a', 'b'])
    p (%w{x y})
  RUBY
  out, status = Open3.capture2e(hgb, '--diff', file)
  raise out unless status.success? && out.include?('native output matches CRuby')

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
    elsif mode == 4
      p ''.ord
    elsif mode == 5
      p [1, nil].sort
    elsif mode == 6
      p [nil, 1].max
    else
      p 2 ** 1000000000
    end
  RUBY
  output, status = Open3.capture2e(hgb, file, '-o', exe)
  raise output unless status.success?
  8.times do |mode|
    out, err, status = Open3.capture3(exe, mode.to_s)
    raise "mode #{mode}: #{out}#{err}" if status.success? || out != "42\n" || !err.include?('blood trap')
  end

  ['[].at', '42.gcd', '2.lcm(1, 2)', '3.digits(2, 4)', '4.pred(2)', '2.gcd(4.0)',
   '4.take(2)', '1.reverse', '1.end_with?(1)', '[].first(n: 3)', '1.ord(3)', '1.floor(1.0)',
   '[1].rotate(nil, 2)', '[1].index(1, 2)', '"a".codepoints(1)', '"\\u{110000}"', '"\\u{fffffff}"',
   '"\\u{D800}"', '"\\u{61 1z}"', '"\\u{41"'].each do |bad|
    File.write(file, bad)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "accepted #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end
end
