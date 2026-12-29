# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)

Dir.mktmpdir('hgb-wide') do |dir|
  source = File.join(dir, 'wide.rb')
  exe = File.join(dir, 'wide')
  File.write(source, <<~'RUBY')
    #: (Integer) -> Integer
    def checked(x)
      2.times { x *= 2 }
      x % 13
    end

    def product(x, n)
      i = 1
      while i <= n
        x *= -i
        i += 1
      end
      x
    end

    n = ARGV[0].to_i
    puts checked(ARGV[1].to_i)
    sum = ARGV[2].to_i
    sign = ARGV[3].to_i
    3.times { |i| sum += i % 2 }
    2.times { sign = -sign }
    puts sum
    puts sign

    left = 2
    right = 3
    n.times do
      next_term = right + left
      left = right
      right = next_term
    end
    puts "#{left}:#{right}"
    value = product(-3, n)
    puts 'product=' + value.to_s
    puts value / right
    puts value % right
    puts value / -right
    puts value % -right
    puts -7 / right
    puts 7 % -right
    puts value.succ
    puts value.odd?
    puts (left << 3) ^ right
    puts value >> 5
    puts value < left
    puts left ** 2
    items = [5, 9]
    puts value * items[0]
    puts value == items[2]
    puts items[value % 2]

    len = 2
    while len <= 100
      len <<= 1
    end
    puts len

    len = 2
    while len <= 100
      len *= 3
    end
    puts len

    len = 2
    len = -5
    i = 0
    while len <= 10
      len <<= 1
      i += 1
      break if i > 5
    end
    puts len

    len = 2
    n = 10
    i = 0
    while len <= n
      len <<= 1
      n += 1 if i == 2
      i += 1
    end
    p len

    len = 2
    i = 0
    while len <= 100
      len <<= 1 if i > 0
      i += 1
      break if i > 5
    end
    puts len

    len = 2
    n = 4611686018427387904
    i = 0
    while len <= n
      len <<= 1
      i += 1
      break if i > 65
    end
    puts len

    len = 1
    arr = [0, 0]
    while len <= arr.length
      len <<= 2
    end
    puts len
  RUBY

  output, status = Open3.capture2e(hgb, source, '-o', exe)
  raise output unless status.success?

  [0, 21, 128, 131].each do |n|
    args = [n.to_s, '8', '-1', '3']
    expected, ruby = Open3.capture2e('ruby', '--disable-gems', source, *args)
    actual, native = Open3.capture2e(exe, *args)
    raise "#{n}: #{actual.inspect} != #{expected.inspect}" unless ruby.success? && native.success? && actual == expected
  end

  # Neither a signed signature, an independent increment nor a negation
  # should acquire a wider representation from a nearby growth cycle.
  max = (1 << 63) - 1
  [[max, 0, 1], [1, max, 1], [1, 0, -max - 1]].each do |values|
    output, status = Open3.capture2e(exe, '128', *values.map(&:to_s))
    raise "expected signed overflow for #{values.inspect}: #{output}" if status.success? || !output.include?('integer_overflow')
  end
end
