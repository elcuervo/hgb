# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-inline') do |dir|
  file = File.join(dir, 'inline.rb')
  File.write(file, <<~'RUBY')
    def price(n)
      n < 0 ? n - (n - 3) : (n + 1) * 7
    end
    def pair(x, y)
      x * 10 + y
    end
    def observe(x)
      puts x
      x
    end
    def scale(x)
      x * 1.5 - 0.25
    end
    def identity(x)
      x
    end
    def residue(x)
      x % 5
    end
    def ordered(n)
      if n > 0
        observe(n + 1) - observe(n)
      else
        n - observe(n + 1)
      end
    end
    i = -2
    while i < 3
      puts price(i + 1)
      puts pair(i + 2, i - 1)
      puts i < 1
      i += 1
    end
    puts pair(observe(1), observe(2))
    puts ordered(4)
    puts ordered(-1)
    puts scale(-1.25)
    total = 0.0
    3.times do
      total = total + 1.0
    end
    puts total
    puts scale(total + 1e-2)
    puts -9223372036854775808
    puts i / -2
    puts i % -2
    sum = -9
    (-3..7).each { |n| sum += residue(n) }
    6.times { |n| sum += identity(n) }
    (9223372036854775806..9223372036854775807).each { |n| sum += residue(n) }
    (4...4).each { |n| sum += observe(n) }
    puts sum
    3.times { |n| sum += observe(n) }
    3.times { |n| sum += identity(observe(n + 4)) }
    puts sum
    # The delta overflows i64, but both individual additions fit.
    sum = -9223372036854775808
    (9223372036854775806..9223372036854775807).each { |n| sum += identity(n) }
    puts sum
  RUBY
  %w[none local all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  # The negative first term underflows before the sum returns to its start.
  File.write(file, <<~'RUBY')
    def identity(n)
      n
    end
    total = -9223372036854775808
    (-1..1).each { |i| total += identity(i) }
    puts total
  RUBY
  exe = File.join(dir, 'overflow')
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, file, '--passes', passes, '-o', exe)
    raise out unless status.success?
    out, err, status = Open3.capture3(exe)
    raise "#{passes}: missing prefix underflow: #{out}#{err}" if status.success? || !out.empty?
  end

  # The unused arm must stay lazy, even when it would overflow at runtime.
  File.write(file, <<~'RUBY')
    def choose(n)
      n > 0 ? n : n + 1
    end
    puts choose(9223372036854775807)
  RUBY
  out, status = Open3.capture2e(hgb, '--diff', file)
  raise out unless status.success?

  # Proof is static: the printed value must not leak into the report.
  File.write(file, "if 2 * 3 < 7\n  puts 'not executed'\nelse\n  puts 0\nend\n")
  out, err, status = Open3.capture3(hgb, '--proof', file)
  raise out + err unless status.success? && out.include?('else excluded') && !out.include?('not executed') && err.empty?
  File.write(file, "def price(n)\n  return 0 if n.nil?\n  return 1 if n.nil?\n  2\nend\nputs price(3)\n")
  %w[--proof --inspect].each do |mode|
    out, err, status = Open3.capture3({ 'PATH' => '' }, hgb, mode, file)
    raise out + err unless status.success? && out.include?('n cannot be nil after L2') &&
                           out.index('Impossible') < out.index('Both paths open') && !out.include?("\e[")
  end
  graph, err, status = Open3.capture3({ 'PATH' => '' }, hgb, '--proof', file, '--dot')
  raise graph + err unless status.success? && graph.include?('style=dashed') && graph.include?('n cannot be nil after L2')
  File.write(file, "n = 0\nputs 1 if n == 0\nputs 2 if n == 1\n")
  out, err, status = Open3.capture3(hgb, '--proof', file)
  raise out + err unless status.success? && out.include?('2 of 4 outcomes excluded') &&
                         out.include?('n == 0 is true after L1') && out.include?('n == 1 is false after L1')
  File.write(file, "def pick\n  x = ARGV[0].to_i\n  return 1 if x > 0\n  return 2 if x <= 0\n  3\nend\nputs pick\n")
  out, err, status = Open3.capture3(hgb, '--proof', file)
  raise out + err unless status.success? && out.include?('x <= 0 is true after L3')
  File.write(file, "def pick(x)\n  puts 1 if x == 0\n  puts 2 if x == 0\nend\npick(1)\n")
  out, err, status = Open3.capture3(hgb, '--proof', file)
  raise out + err unless status.success? && out.include?('0 of 4 outcomes excluded')
  File.write(file, "if false\n  puts [1, 'bad']\nend\n")
  out, err, status = Open3.capture3(hgb, '--proof', file)
  raise out + err unless status.exitstatus == 1 && out.include?('then excluded') && out.include?('Type check failed') &&
                         out.include?("puts [1, 'bad']") && err.include?("#{file}:2:")
  graph, err, status = Open3.capture3(hgb, '--proof', file, '--dot')
  raise graph + err unless status.exitstatus == 1 && graph.include?('then excluded') && err.include?("#{file}:2:")
end
