# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)

Dir.mktmpdir('hgb-sparse') do |dir|
  compare = lambda do |name, code, passes = 'all'|
    source = File.join(dir, "#{name}.rb")
    File.write(source, code)
    output, status = Open3.capture2e(hgb, '--diff', source, '--passes', passes)
    raise "#{name} (#{passes}): #{output}" unless status.success? && output.include?('native output matches CRuby')
  end

  # Spinel bm_sieve. Both sieves advance before indexing, so the last
  # read can be outside the initial allocation and stores can extend it.
  compare.call('bm_sieve', <<~'RUBY')
    num = 500
    count = 0
    flags0 = Array.new(8192, 1)
    k = 0
    while k < num
      k = k + 1
      count = 0
      flags = Array.new(8192, 1)
      i = 2
      while i < 8192
        i = i + 1
        if flags[i] == 1
          j = i * i
          while j < 8192
            j = j + i
            flags[j] = 0
          end
          count = count + 1
        end
      end
    end
    puts count
    puts "done"
  RUBY

  # Ruby's so_sieve, with the final count printed for the oracle.
  compare.call('so_sieve', <<~'RUBY')
    num = 500
    count = i = j = 0
    flags0 = Array.new(8192,1)
    k = 0
    while k < num
      k += 1
      count = 0
      flags = flags0.dup
      i = 2
      while i<8192
        i += 1
        if flags[i]
          j = i*i
          while j < 8192
            j += i
            flags[j] = nil
          end
          count += 1
        end
      end
    end
    puts count
  RUBY

  edges = <<~'RUBY'
    def replace(a, i, value)
      old = a[i]
      a[i] = value
      old
    end

    a = [-9223372036854775808, nil, 0, 9223372036854775807]
    puts a
    puts a[-4]
    puts a[-5].nil?
    puts a[4] == nil
    puts nil != a[3]
    puts a[-9223372036854775808] == a[9223372036854775807]
    puts a[1] != 0
    if a[2] then puts 42 else puts 0 end
    if a[1] then puts 0 else puts 43 end
    x = nil
    puts x
    x = replace(a, -3, 7)
    puts x.nil?
    x = replace(a, 1, nil)
    puts x + 1
    x = a[8]
    puts "[#{x}]"
    b = a
    a[8] = 11
    b[6] = nil
    b << a[5]
    a << -1
    puts b.length
    puts b[-1]
    puts b[-3] + 9
    c = b.dup
    a[0] = nil
    a[8] = nil
    c[1] = 2
    c[-3] += 4
    c << nil
    puts a
    puts c
    puts c.length

    d = Array.new(5)
    d[3] = 19
    d[7] = nil
    d[6] = 1
    puts d
    i = 0
    while i < d.length
      if d[i] == nil then d[i] = i else d[i] += i end
      puts d[i]
      d[i] = nil
      puts d[i].nil?
      d[i] = i + 1
      puts d[i] * 2
      i += 1
    end
    puts d
    puts Array.new(0, nil)
    puts Array.new(3, nil)
    puts Array.new(4)[0].nil?
    puts Array.new(4, 7)[-4]
    puts Array.new(4, 7)[-5]
    puts Array.new(4, 7)[4]
    e = []
    e[-0] = nil
    e << 0
    e[0] = 3
    e[-1] = nil
    puts e
  RUBY
  %w[none all].each { |passes| compare.call('edges', edges, passes) }

  compare.call('output', <<~'RUBY')
    puts Array.new(8193)
    a = Array.new(8194, nil)
    a[8191] = -1
    a[8193] = 0
    puts a
  RUBY

  source = File.join(dir, 'bounds.rb')
  File.write(source, <<~'RUBY')
    mode = ARGV[0].to_i
    a = [nil]
    puts 17
    if mode == 0
      a[-2] = 42
    elsif mode == 1
      a[2] += 1
    elsif mode == 2
      puts a[-2] + 1
    elsif mode == 3
      i = 0
      while i < a.length
        puts a[i] * 2
        i += 1
      end
    elsif mode == 4
      a[0] = nil
      puts a[0] + 1
    elsif mode == 5
      a[9223372036854775807] = nil
    elsif mode == 6
      puts Array.new(9223372036854775807).length
    else
      a[mode] = 9
      a << nil
      b = a.dup
      b[-2] += 1
      puts a.length
      puts a[-2]
      puts b[-2]
      puts b[-3].nil?
      puts b[-1].nil?
    end
    puts 42
  RUBY
  %w[none all].each do |passes|
    exe = File.join(dir, passes)
    output, status = Open3.capture2e(hgb, source, '--passes', passes, '-o', exe)
    raise output unless status.success?
    7.times do |mode|
      expected, _, ruby = Open3.capture3('ruby', '--disable-gems', source, mode.to_s)
      actual, err, native = Open3.capture3(exe, mode.to_s)
      next if !ruby.success? && !native.success? && actual == expected

      raise "#{passes} failure case #{mode}: #{actual.inspect} != #{expected.inspect}\n#{err}"
    end

    # Only the native sparse representation can exercise this size without
    # trying to allocate almost LONG_MAX bytes in the CRuby oracle.
    index = (2**63 - 1) / 8 - 2
    actual, err, native = Open3.capture3(exe, index.to_s)
    expected = "17\n#{index + 2}\n9\n10\ntrue\ntrue\n42\n"
    raise "#{passes} large gap: #{actual.inspect}\n#{err}" unless native.success? && actual == expected
  end
end
