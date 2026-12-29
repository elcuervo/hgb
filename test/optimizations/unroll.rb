# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-unroll') do |dir|
  file = File.join(dir, 'unroll.rb')
  File.write(file, <<~'RUBY')
    STEPS = [-4, 0, -4, 3]
    WEIGHTS = [3, -2, 7]
    MUTABLE = [5, 6, 7]
    SHARED = [11, 12]
    DIRECT = [8, 9]
    WIDE = [-1, 1, 3, 6, 7, 8, 9, 10]

    def record(log, a, b)
      log << a
      log << b
      a + b
    end

    def extend_once(values, n)
      if n == 5
        values << 8
        values[1] = 2
      end
      n
    end

    def shared
      SHARED
    end

    log = []
    puts STEPS.sum { |x| WEIGHTS.count { |y| record(log, x, y) > 0 } }
    puts log
    puts STEPS.count { _1 }
    puts WIDE.sum { |a| WIDE.count { |b| WIDE.sum { |c| c + b } > a } }
    puts STEPS.sum { |x| STEPS[x] || 0 }
    alias_values = MUTABLE
    puts MUTABLE.sum { extend_once(alias_values, _1) }
    puts MUTABLE
    other = shared
    other[0] = 0
    puts SHARED.count { _1 == 0 }
    DIRECT[1] = -9
    puts DIRECT.sum { _1 }
  RUBY
  %w[all none].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  # Reassociation would hide the intermediate overflow in checked i64.
  File.write(file, <<~'RUBY')
    NUMS = [9223372036854775807, 1, -1]
    puts NUMS.sum { _1 }
  RUBY
  exe = File.join(dir, 'overflow')
  %w[all none].each do |passes|
    out, status = Open3.capture2e(hgb, file, '--passes', passes, '-o', exe)
    raise out unless status.success?
    out, status = Open3.capture2e(exe)
    raise "#{passes}: #{out}" unless !status.success? && out.include?('integer_overflow')
  end
end
