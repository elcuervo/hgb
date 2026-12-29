# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)

Dir.mktmpdir('hgb-integers') do |dir|
  source = File.join(dir, 'integers.rb')
  exe = File.join(dir, 'integers')
  File.write(source, <<~'RUBY')
    MASK = ~(-1 ^ 255)
    LOW = -9_223_372_036_854_775_808

    #: (Integer, Integer) -> Integer
    def quotient(x, y)
      x / y
    end

    def take(log, value)
      log << value
      value
    end

    a = (ARGV[0] || -7).to_i
    b = (ARGV[1] || 3).to_i
    puts quotient(a, b)
    puts a % b
    puts a & b
    puts a | b
    puts a ^ b
    puts ~a
    puts ~LOW
    puts LOW / 3
    puts LOW % -1
    puts -7 / 3
    puts 7 / -3
    puts -7 / -3
    puts 24 / 3 / 2 * 4 % 7
    puts 1 | 2 ^ 1 & 3 + 1
    puts 1 | 1 ^ 1
    puts a & 1 == 0

    log = []
    puts -take(log, 7) / take(log, 3)
    puts ~take(log, 5) ^ take(log, 8)
    puts log
    puts -log[0] + 1
    puts -(log[1] + 4)
    values = [a, b]
    values[0] /= b
    values[1] ^= a
    values[1] &= MASK
    values[1] |= 1
    puts values
    x = a
    x /= b
    3.times { |i| x ^= i | 2 }
    x &= MASK
    x |= 16
    puts x
  RUBY
  output, status = Open3.capture2e(hgb, source, '-o', exe)
  raise output unless status.success?

  min = -(1 << 63)
  [[], [7, -3], [-7, -3], [-6, 3], [0, -1], [min, 1], [min, 3], [min, min],
   [min + 1, -1], [1, min], [-1, min], [-1 - min, -3]].each do |values|
    args = values.map(&:to_s)
    expected, ruby = Open3.capture2e('ruby', '--disable-gems', source, *args)
    actual, native = Open3.capture2e(exe, *args)
    raise "#{values.inspect}: #{actual.inspect} != #{expected.inspect}" unless ruby.success? && native.success? && actual == expected
  end

  [[1, 0], [min, -1]].each do |a, b|
    out, err, status = Open3.capture3(exe, a.to_s, b.to_s)
    raise "expected trap at #{a} / #{b}: #{out}#{err}" if status.success? || !out.empty?
  end

  File.write(source, <<~'RUBY')
    def floors(n)
      p n / 4
      p n / 1, n / 2, n / 8, n / 4_611_686_018_427_387_904
      p n / -2, n / 3
      p n % 1, n % 7, n % 256, n % 9223372036854775807
      p n / 2.0
    end
    floors(-9_223_372_036_854_775_808)
    floors(-9_223_372_036_854_775_807)
    floors(-1)
    floors(9)
    floors(Integer(ARGV[0] || 0))
  RUBY
  %w[none all].each do |passes|
    output, status = Open3.capture2e(hgb, '--diff', source, '--passes', passes, '--', '-7')
    raise "#{passes}: #{output}" unless status.success?
  end

  {
    'puts 5 / (2 - 2)' => 'division by zero',
    "puts #{min} / -1" => 'integer overflow',
    "puts -(#{min})" => 'integer overflow'
  }.each do |invalid, message|
    File.write(source, invalid)
    output, status = Open3.capture2e(hgb, '--check', source)
    raise "#{invalid}: #{output}" unless status.exitstatus == 1 && output.include?(message)
  end

  ['puts ~true', 'puts 1 ^ false', 'puts 1 | "a"', 'puts [] & 3', 'puts 2 / true'].each do |invalid|
    File.write(source, invalid)
    output, status = Open3.capture2e(hgb, '--check', source)
    raise "expected rejection: #{invalid}\n#{output}" unless status.exitstatus == 1 && output.include?("#{source}:1:")
  end
end
