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
  RUBY
  %w[none local all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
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
  File.write(file, "if false\n  puts [1, 'bad']\nend\n")
  out, err, status = Open3.capture3(hgb, '--proof', file)
  raise out + err unless status.exitstatus == 1 && out.include?('then excluded') && out.include?('Type check failed') &&
                         out.include?("puts [1, 'bad']") && err.include?("#{file}:2:")
  graph, err, status = Open3.capture3(hgb, '--proof', file, '--dot')
  raise graph + err unless status.exitstatus == 1 && graph.include?('then excluded') && err.include?("#{file}:2:")
end
