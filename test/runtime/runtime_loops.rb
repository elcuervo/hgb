# frozen_string_literal: true

require 'json'
require 'open3'
require 'rbconfig'
require 'tmpdir'

hgb = File.expand_path(ARGV.fetch(0))
Dir.mktmpdir('hgb-loops') do |dir|
  entry = File.join(File.realpath(dir), 'run.rb')
  profile = File.join(dir, 'profile.json')
  run = lambda do |source, *args|
    File.write(entry, source)
    Open3.capture3({ 'PATH' => '' }, hgb, 'run', entry, '--runtime', 'blood', *args)
  end
  compare = lambda do |source, *args, branches: nil|
    out, err, status = run.call(source, *args)
    raise err unless status.success? && err.empty?
    want, errors, ref = Open3.capture3(RbConfig.ruby, '--disable-gems', entry)
    raise errors unless ref.success?
    raise "#{want.inspect} != #{out.inspect}" unless want == out
    next unless branches

    traced, log, result = run.call(source, '--trace')
    observed = log.lines(chomp: true).grep(/\Aobserved branch /)
    expected = branches.map { |site| "observed branch #{entry}:#{site}" }
    raise "#{traced}\n#{log}" unless result.success? && traced == want && observed == expected
  end

  compare.call(<<~'RUBY', '--profile-out', profile)
    def compound(value, n)
      result = n.times do
        value += (value - 2) / 3
      end
      puts [result, value].inspect
    end
    compound(-5, 10)
    compound(25, 17)
    compound(0, -3)
    x = 1
    12.times do |i|
      x += i
    end
    puts x
  RUBY
  raise 'times backedges' unless JSON.parse(File.read(profile)).fetch('backedges') == 39

  compare.call(<<~'RUBY', '--profile-out', profile)
    def sequence(x, k, c, m, n)
      while n > 0
        x = (x * k + c) % m
        n -= 1
      end
      puts n
      x
    end
    puts sequence(-99, 4, 11, 23, 0)
    puts sequence(-7, 5, 2, 17, 1)
    puts sequence(-7, 5, 2, 17, 2)
    puts sequence(-7, 5, 2, 17, 8193)
    puts sequence(2, 48271, 0, 2147483647, 10000)
    puts sequence(3, 0, 9, 1, 111)
    puts sequence(1, 1, 13, 5000000000, 97)
    puts sequence(-7, 5, 2, -17, 93)
    puts sequence(2, -12, 3, 17, 41)
  RUBY
  data = JSON.parse(File.read(profile))
  row = data.fetch('observations').find { |call| call.fetch('message') == 'sequence' }
  trips = [0, 1, 2, 8193, 10000, 111, 97, 93, 41]
  raise row.inspect unless row['calls'] == trips.size && row['backedges'] == trips.sum && data['backedges'] == trips.sum

  compare.call(<<~'RUBY', '--profile-out', profile)
    def indexed(x, i, last, k, m)
      while i < last
        x = (x * k + i) % m
        i += 1
      end
      puts x
      until i < 0
        x = (i + x) % m
        i -= 1
      end
      puts i
      x
    end
    puts indexed(-8, -9, 512, 31, 65521)
    puts indexed(7, 0, 33, 3, 2305843009213693951)
    puts indexed(0, -3, 1, 0, 1)
    puts indexed(2, -7, 3, 5, 12)
  RUBY
  raise 'indexed backedges' unless JSON.parse(File.read(profile)).fetch('backedges') == 521 + 513 + 33 + 34 + 4 + 2 + 10 + 4

  compare.call <<~'RUBY'
    def totals(i, last, acc)
      while i <= last do
        acc += i
        i += 1
      end
      puts i
      puts acc
      until i <= 0
        acc += (i * 7 + 3) % 29
        i -= 1
      end
      puts i
      acc
    end
    puts totals(5, 3, -4)
    puts totals(5, 5, 1)
    puts totals(-3, 13, 0)
    puts totals(0, 5000, -18)
    i = 2000
    sum = -8
    while i >= 2
      sum += (3 + i) % 11
      i -= 1
    end
    puts i
    puts sum
    x = 2
    n = 6
    until n < 1
      x = (n * x + 1) % 37
      n = n - 1
    end
    puts x
    i = 0
    limit = 32
    while i < limit
      limit -= 3
      i += 1
    end
    puts i
    puts limit
  RUBY

  compare.call <<~'RUBY'
    values = [4, -7, 12, 15, 0]
    copy = values
    i = 0
    total = 0
    while i < values.length
      copy[i] += i * 2
      total += values[i] ^ (i >> 1)
      values[-1] -= total % 11
      i += 1
    end
    puts values.join(':')
    puts total
    while values.size < 13
      copy << values[-1] + 3
    end
    puts copy.join(',')
    i = 0
    while i < 6
      values[i] = values[i + 10]
      i += 1
    end
    puts values.join(':')
    def record(n)
      puts n
      n * 2
    end
    while i > 1
      total += record(i)
      i -= 1
    end
    puts total
  RUBY

  # The inner loop is skipped at first and only runs in the optimized outer loop.
  branches = ['3:1 while taken', '5:3 while skipped', '5:3 while taken', '3:1 while skipped']
  compare.call(<<~'RUBY', '--profile-out', profile, branches: branches)
    i = 0
    total = 7
    while i < 10
      j = i
      while j > 0
        total += j
        j -= 1
      end
      i += 1
    end
    puts total
    puts j
    puts i
  RUBY
  raise 'nested backedges' unless JSON.parse(File.read(profile)).fetch('backedges') == 55

  # Both outcomes can occur in one run. Repeated visits must not flood stderr.
  branches = [
    '2:3 unless taken else skipped', '16:1 until taken', '2:3 unless skipped else taken',
    '5:12 if taken', '7:12 if taken', '5:12 if skipped', '7:12 if skipped',
    '8:3 if taken else skipped', '8:3 if skipped else taken', '16:1 until skipped', '20:1 while skipped'
  ]
  compare.call(<<~'RUBY', branches: branches)
    def choose(v)
      unless v
        return 8
      else
        puts 0 if v == 0
      end
      return 1 if v < 2
      if v == 2
        return 2
      else
        return 3
      end
    end
    puts choose(nil)
    i = 0
    until i == 100
      puts choose(i)
      i += 1
    end
    while false
      puts 99
    end
  RUBY

  compare.call <<~'RUBY'
    class Steps
      def count(n)
        if n < 3
          2
        else
          count(n - 2) + count(n - 3)
        end
      end
      alias_method :old, :count
    end
    steps = Steps.new
    puts steps.count(22)
    puts steps.count(-9)
    class Steps
      def count(n)
        n + 5
      end
    end
    puts steps.old(10)
    puts steps.count(10)
    def trace(n)
      if n < 2
        n
      else
        puts n
        trace(n - 1) + trace(n - 2)
      end
    end
    puts trace(6)
  RUBY

  # A recursive visit must not overwrite a caller's active parser. Both
  # postfix guards change outcome across calls to the same source range.
  compare.call <<~'RUBY'
    def walk(n)
      return 0 if n == 0
      puts n if n == 2
      pair = [
        n,
        walk(n - 1)
      ]
      pair[0] + pair[1]
    end
    puts walk(3)
    puts walk(0)
    puts walk(4)
  RUBY

  # Both return guards first change outcome after the method is hot.
  branches = [
    '10:1 while taken', '4:12 if skipped', '5:23 if skipped', '10:1 while skipped',
    '4:12 if taken', '5:23 if taken'
  ]
  compare.call(<<~'RUBY', '--profile-out', profile, branches: branches)
    def quote(amount, count)
      base = amount
      amount += count * 3
      return 0 if count == 0
      return base / count if count < 0
      (amount * 7 + base) % 101
    end
    i = 1
    total = 0
    while i <= 40
      total += quote(i, i % 5 + 1)
      i += 1
    end
    puts total
    puts quote(8, 0)
    puts quote(-9, -2)
  RUBY
  row = JSON.parse(File.read(profile)).fetch('observations').find { |call| call.fetch('message') == 'quote' }
  raise row.inspect unless row['calls'] == 42 && row['backedges'].zero?

  compare.call <<~'RUBY'
    class Rate
      def initialize(fee)
        @fee = fee
      end
      def bill(amounts)
        prices = amounts
        amounts = prices.length
        prices[-1] * amounts + @fee
      end
      alias_method :original, :bill
    end
    local = Rate.new(2)
    remote = Rate.new(11)
    i = 0
    while i < 16
      puts local.bill([1, i])
      i += 1
    end
    puts remote.original([1, 2, 3])
    class Rate
      def bill(amounts)
        amounts[0] - @fee
      end
    end
    puts remote.bill([22, 30])
    puts local.original([22, 30])
  RUBY

  # Guard an array-specific instruction before even the preceding append.
  # A miss must execute the entire original method exactly once.
  compare.call <<~'RUBY'
    def record_size(items, log)
      log << 1
      items.size
    end
    def add(left, right)
      left + right
    end
    def scaled(value, factor = 2)
      factor * value
    end
    log = []
    i = 0
    while i < 24
      puts record_size(log, log)
      puts add(i, 3)
      puts scaled(i)
      i += 1
    end
    puts record_size({'a' => 1, 'b' => 2}, log)
    puts record_size([3], log)
    puts log.length
    puts add('first', 'last')
    puts scaled(4, 5)
  RUBY

  { '81 / n' => [0, 'division by zero'], '81 * n' => [2**61, 'integer overflow'] }.each do |expression, (bad, error)|
    out, err, status = run.call(<<~RUBY)
      def cost(n)
        #{expression}
      end
      def wrapper(n)
        cost(n)
      end
      i = 1
      while i <= 16
        cost(i)
        i += 1
      end
      wrapper(#{bad})
    RUBY
    raise err unless status.exitstatus == 1 && out.empty? && err.include?("#{entry}:2:6: #{error}") &&
      err.lines.drop(1).map(&:strip) == ["from #{entry}:5", "from #{entry}:12"]
  end

  # Overflow after the first back-edge must preserve the original source
  # location and frame; a negative initial sum can hide a large delta.
  compare.call <<~'RUBY'
    i = 0
    x = -9223372036854775808
    while i < 3
      x += 5000000000000000000
      i += 1
    end
    puts x
  RUBY
  { 'x += i' => 'integer overflow', 'x = 10 / (2 - i)' => 'division by zero',
    'x = (x * 2 + i) % 9223372036854775807' => 'integer overflow',
    'x = (x * 2) % 9223372036854775807' => 'integer overflow' }.each do |stmt, error|
    start = stmt.include?('*') ? 3_000_000_000_000_000_000 : 9_223_372_036_854_775_806
    out, err, status = run.call("puts 42\ni = 1\nx = #{start}\nwhile i < 5\n  #{stmt}\n  i += 1\nend\nputs 99\n")
    raise "#{stmt}: #{out} #{err}" unless status.exitstatus == 1 && out == "42\n" &&
      err.match?(/run\.rb:5:\d+: #{error}/) && err.include?("from #{entry}:4")
  end
  # The inner body first runs successfully, then traps after the outer loop
  # has switched to register execution. Keep both frames, exactly once.
  out, err, status = run.call(<<~'RUBY')
    i = 0
    x = 1
    while i < 3
      j = 0
      while j < 4
        x += 1 / (5 - i * 4 - j)
        j += 1
      end
      i += 1
    end
    puts x
  RUBY
  raise err unless status.exitstatus == 1 && out.empty? && err.include?('division by zero') &&
    err.lines.drop(1).map(&:strip) == ["from #{entry}:5", "from #{entry}:3"]
  puts 'Runtime loop checks passed'
end
