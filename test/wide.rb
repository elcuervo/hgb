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
