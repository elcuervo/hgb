# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-output') do |dir|
  source = File.join(dir, 'output.rb')
  exe = File.join(dir, 'output')
  File.write(source, <<~'RUBY')
    def ratios(x)
      puts x / 3
      puts x / 100
      puts x / 9223372036854775807
    end
    ratios(-9223372036854775807 - 1)
    ratios(-101)
    ratios(-100)
    ratios(-99)
    ratios(-1)
    ratios(0)
    ratios(9223372036854775807)

    def scaled(x, y)
      while x <= 38
        xx = x * x
        yy = y * y
        break if xx + yy > 2000
        a, b = (xx - yy) / 15, (x * y * 2) / 17
        putc a
        putc b
        x += 1
      end
    end
    scaled(-38, 17)
    def channel(i, mode)
      n = i & 255
      if i == 2
        if mode == 1
          n = 256
        elsif mode == 2
          n = 12 / (i - 2)
        elsif mode == 3
          n = (5.0 / (i - 2)).to_i
        elsif mode == 4
          n = 9223372036854775807 + i
        elsif mode == 5
          n = 1 << (i + 61)
        elsif mode == 6
          u = 1
          while u < 4
            square = u * u
            break if square >= 10
            u = 4294967296
            n = u * u
          end
        elsif mode == 7
          j = 9223372036854775807
          while j <= 9223372036854775807
            j += 1
            n = j > 0 ? 256 : 65
            break
          end
        end
      end
      n
    end
    def stream(count, mode)
      i = 0
      while i < count
        putc "|"
        print channel(i, mode).chr
        putc -1
        i += 1
        break if i == 8201
        next if i % 3 == 1
        putc i + 256
      end
      print "end"
      putc "界x"
      putc ""
      puts "!"
    end
    line = "header"
    puts line
    print line
    puts "\n"
    stream(ARGV[0].to_i, ARGV[1].to_i)
    putc 65
    putc 66
    $stderr.puts "middle"
    putc 67
    print 0.chr
  RUBY
  %w[none all].each do |passes|
    log, built = Open3.capture2e(hgb, source, '--passes', passes, '-o', exe)
    raise "#{passes}: #{log}" unless built.success?
    [0, 1, 17, 9000].each do |count|
      args = [count.to_s, '0']
      out, err, ruby = Open3.capture3('ruby', '--disable-gems', source, *args, binmode: true)
      actual, errors, native = Open3.capture3(exe, *args, binmode: true)
      raise "#{passes}: count=#{count}" unless ruby.success? && native.success? && out == actual && err == errors
    end
    merged, status = Open3.capture2e(exe, '1', '0', binmode: true)
    raise "#{passes}: interleaving #{merged.inspect}" unless status.success? && merged.end_with?("ABmiddle\nC\0")

    %w[1 2 3 4 5 6 7].each do |mode|
      actual, errors, native = Open3.capture3(exe, '10', mode, binmode: true)
      # Ruby promotes overflow to bignum before chr rejects it. The typed
      # native subset traps earlier, with the same successful byte prefix.
      out, _, ruby = Open3.capture3('ruby', '--disable-gems', source, '10', mode, binmode: true)
      raise "#{passes}: mode=#{mode} #{actual.inspect} #{errors}" unless !ruby.success? && native.exitstatus == 101 && actual == out
    end
  end
end
