# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-kernels') do |dir|
  file = File.join(dir, 'kernels.rb')
  File.write(file, <<~'RUBY')
    def rolling(a, h, i)
      while i < a.length
        h = ((h * 2147483647) % 2147483648 + a[i]) % 2147483648
        i += 1
      end
      puts i
      h
    end
    a = Array.new(13, 2147483647)
    puts rolling(a, 2147483647, 0)
    a[8] = -9
    puts rolling(a, 3, 0)
    puts rolling(a, 8, -1)
    a[4] = 2147483648
    puts rolling(a, 1, 0)
    puts rolling(a, -10, 0)
    puts rolling(a, 2147483648, 13)
    puts rolling(a, 0, 14)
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
    def add_to(src:, dst:)
      dst[0] += src[0]
      dst[0] + 1
    end
    def private_work(input)
      scratch = Array.new(1, 2)
      add_to(dst: scratch, src: input)
      answer = add_to(src: input, dst: scratch)
      answer + scratch[0]
    end
    def external_work(input)
      scratch = Array.new(1, 2)
      add_to(src: scratch, dst: input)
      input[0] + 2
    end
    def rebound_work(input)
      scratch = Array.new(1, 2)
      scratch = input
      add_to(src: input, dst: scratch)
      scratch[0] + 1
    end
    input = [3]
    total = 0
    i = 0
    while i < 8
      total += private_work(input)
      i += 1
    end
    puts total
    i = 0
    while i < 3
      total += external_work(input)
      i += 1
    end
    puts total
    i = 0
    while i < 3
      total += rebound_work(input)
      i += 1
    end
    puts total
    puts input
    def repeated(rounds, n)
      r = 1
      result = 7
      while r < rounds
        r += 1
        result = 0
        scratch = Array.new(n, 3)
        i = 0
        while i < n
          if scratch[i] == 3
            scratch[i] = i
            result += scratch[i]
          end
          i += 1
        end
      end
      p r
      result
    end
    p repeated(0, -1)
    p repeated(5, 4)
    # A loop-carried accumulator and mutable external storage both veto reuse.
    r = 0
    total = 3
    while r < 6
      temp = Array.new(1, 1)
      temp[0] = total
      total += temp[0]
      r += 1
    end
    p total
    a = Array.new(1, 5)
    i = 0
    while i < 5
      a[0] += 1
      i += 1
    end
    p a[0]
    i = 0
    while i < 3
      tmp = Array.new(1, 0)
      tmp[0] = i
      total = tmp[0] + 7
      i += 1
    end
    p total
    class Link
      attr_reader :term, :tail
      def initialize(term, tail)
        @term = term
        @tail = tail
      end
    end
    def chain(first, second)
      a = Link.new(first, Link.new(second, nil))
      b = Link.new(second, nil)
      acc = 0
      6.times do |i|
        cur = i == 3 ? nil : (i < 2 ? b : a)
        while cur
          acc += cur.term
          cur = cur.tail
        end
        p cur.nil?
        p acc
      end
      acc
    end
    p chain(7, 5)
    p chain(-6, 2)
    class Counter
      attr_accessor :term, :tail
      def initialize(n, tail)
        @term = n
        @tail = tail
      end
    end
    head = Counter.new(3, Counter.new(1, nil))
    value = 0
    4.times do |i|
      head.term = i
      it = i < 0 ? nil : head
      while it
        value += it.term
        it = it.tail
      end
    end
    p value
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
