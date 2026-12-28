# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-kernels') do |dir|
  file = File.join(dir, 'kernels.rb')
  File.write(file, <<~'RUBY')
    def scalar(n)
      a = Array.new(n, 2)
      i = 0
      while i < n
        a[i] = i * 7
        i += 1
      end
      a[-1] + 11
    end
    def sum(n, rounds)
      i = 0
      s = 5
      while i < rounds
        s += scalar(n)
        i += 1
      end
      s + i
    end
    while 1 < 0
      unassigned = 1
    end
    p unassigned
    k = 0
    while k < 3
      assigned = k + 7
      k += 1
    end
    p assigned
    puts sum(-1, 0)
    puts sum(4, 3)
    def tick(a)
      a[0] += 1
      a[0] + 1
    end
    x = [1]
    i = 0
    s = 0
    while i < 7
      s += tick(x)
      i += 1
    end
    puts x[0]
    puts s
    def show(n)
      puts n
      n
    end
    i = 0
    while i < 3
      s += show(13)
      i += 1
    end
    i = 1
    while i < 7
      s += scalar(i)
      i += 1
    end
    puts s
    def series(n)
      if n < 5
        n
      else
        series(n - 5) + series(n - 2)
      end
    end
    def fixed(n)
      if n < 11
        4
      else
        fixed(n - 6) + fixed(n - 9)
      end
    end
    def boundary(n)
      if n < 3
        4611686018427387903
      else
        boundary(n - 1) + boundary(n - 2)
      end
    end
    def large_base(n)
      if n < 1000000
        n
      else
        large_base(n - 2) + large_base(n - 1)
      end
    end
    (-3..28).each { |x| puts series(x); puts fixed(x) }
    puts boundary(3)
    puts large_base(1000010)
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end
end
