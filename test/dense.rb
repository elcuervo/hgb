# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-dense') do |dir|
  compare = lambda do |name, code|
    source = File.join(dir, "#{name}.rb")
    File.write(source, code)
    %w[none all].each do |passes|
      output, status = Open3.capture2e(hgb, '--diff', source, '--passes', passes)
      raise "#{name} (#{passes}): #{output}" unless status.success? && output.include?('native output matches CRuby')
    end
  end

  compare.call('readonly', <<~'RUBY')
    def read(a, i)
      p a[i]
    end

    a = Array.new(5) { |i| i * 7 - 3 }
    b = a.dup
    read(a, -9223372036854775808)
    read(a, -6)
    read(b, -5)
    read(b, -1)
    read(a, 0)
    read(a, 4)
    read(a, 5)
    read(b, 9223372036854775807)
    read([], -1)
    p Array.new(4) { -3 }
    p Array.new(0) { 7 }
    p a.sum { |x| x + 1 }
  RUBY

  compare.call('alias', <<~'RUBY')
    def append(a)
      a << 31
      7
    end

    def replace(a, index, value)
      a[index] = value
    end

    a = [1, 2, 3]
    b = a
    a[-1] += append(b)
    p a
    copy = a.dup
    replace(b, 1, nil)
    p a
    p copy
    p b.shift
    b[-1] = 17
    b[9] = 30
    b[6] = 45
    b[3] = 13
    p a
    copy = a.dup
    a.reverse!
    p b
    p copy
    p b.pop
    b[1] = nil
    p a.count { |x| x.nil? }
    p b == copy
    p b == a.dup
  RUBY

  compare.call('nested', <<~'RUBY')
    def allocate(i)
      row = Array.new(4) { |j| i * 4 + j }
      row[1]
    end

    a = Array.new(12) { |i| allocate(i) }
    p a
    b = (-1..13).map { |i| a[i] }
    p b
    p Array.new(4) { |i| b[11 + i] }
    rows = Array.new(9) { |i| Array.new(i + 1) { |j| i + j } }
    rows[6][-1] = 81
    p rows[6][-1]
    p rows[5][-1]
  RUBY

  compare.call('implicit_nil', <<~'RUBY')
    a = Array.new(6)
    p a.shift
    p a.pop
    a[0] = 8
    a[1] = 9
    p a == [8, 9, nil, nil]
    a.reverse!
    p a
    a[0] = 0
    a[1] = 1
    a[2] = 2
    p a
    p a.shift
    p a.pop
    a << 12
    a << nil
    p a
    a.reverse!
    p a
  RUBY
end
