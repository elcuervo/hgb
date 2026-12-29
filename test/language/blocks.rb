# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-blocks') do |dir|
  file = File.join(dir, 'blocks.rb')
  File.write(file, <<~'RUBY')
    OFFSETS = [-2, 0, 1]

    def record(log, n)
      log << n
      n
    end

    def nearby(n)
      OFFSETS.sum { |x| OFFSETS.count { |y| x + y == n } }
    end

    i = 90
    base = 42
    log = []
    values = Array.new(7) do |i; base|
      base = record(log, i - 3)
      n = nearby(base)
      if n == 0
        record(log, 100)
      elsif n == 1 && base < 0
        record(log, 200)
      elsif n == 2
        base + n
      else
        base * n
      end
    end
    puts values
    puts log
    puts i
    puts base
    puts values.count { _1 == 100 }
    puts values.sum { |x| x + OFFSETS.count { _1 < x } }
    puts Array.new(3) { _1 * _1 }
    puts [0, nil, 7].count { _1 }
    puts [0, nil, 7].sum { _1 || 5 }
    puts [1, 2].sum { [3].sum { _1 } + [5].sum { _1 } }
    puts [1, 2].count { "#{_1}" == "2" }
    puts [].sum { record(log, 9) }
    puts [].count { record(log, 8) }
    puts log

    def invoke
      yield
    end

    def bounce(n)
      invoke { return n + 4 }
    end

    def pass(log, n)
      yield(record(log, n + 1))
    end

    def twice(log, n)
      pass(log, record(log, n)) do |value|
        result = value + value
        return result + n
      end
    end

    puts bounce(7) + bounce(-3)
    i = 0
    total = 4
    while i < 100
      total += bounce(3)
      total += bounce(-2)
      i += 1
    end
    p total, i
    puts twice(log, 12)
    puts pass(log, 20) { _1 + 10 }
    puts invoke { |missing| missing.nil? }
    puts log
  RUBY
  %w[all none].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  [
    'puts _1', 'puts [1].sum { |x| _1 }', 'puts [1].count { || _1 }',
    'puts [1].sum { _1 + [2].sum { _1 } }', 'puts [1].sum { [2].sum { _1 } + _1 }',
    'puts [1].count { |x| "#{_1}" }', 'puts [1].sum { "text" }',
    'values = Array.new(2) { |i| local = i + 1; local }; puts local',
    'n = 0; puts [1].sum { |i| n = i; n }', 'puts [1].count { break }',
    'def bad; yield; yield; end', 'def f; yield; end; puts f',
    'def f; yield; end; f { return 3 }',
    'def f; yield; end; def g; f { return 1 }; 2; end',
    'def f; yield; end; def g; 2 + f { return 1 }; end',
    'def f; yield; end; def g; f { return 1 } + 2; end',
    'def f; yield; end; def g; f { return 1 } if true; end',
    'def f; yield; end; def g; f { return 1; 2 }; end'
  ].each do |bad|
    File.write(file, bad)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "expected rejection for #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end
end
