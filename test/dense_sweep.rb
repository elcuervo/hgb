# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-sweeps') do |dir|
  file = File.join(dir, 'sweeps.rb')
  exe = File.join(dir, 'sweeps')
  File.write(file, <<~'RUBY')
    def sweep(a, rounds, sum)
      i = 17
      while rounds > 0
        i = 0
        while i < a.size
          a[i] += i
          sum += a[i]
          i += 1
        end
        rounds -= 1
      end
      p rounds, i, sum
    end

    def explicit(a, rounds)
      sum = 5
      while rounds > 0
        k = 0
        while k < a.length
          a[k] = a[k] + k
          sum = sum + a[k]
          k += 1
        end
        rounds = rounds - 1
      end
      sum
    end

    mode = ARGV[0].to_i
    rounds = ARGV[1].to_i
    puts 42
    if mode == 0
      a = [-17, 3, -5, 8, 1]
      b = a
      sweep(a, rounds, -35)
      p b
      p explicit(b, rounds)
      p a
      sweep([], rounds, 2)
      a.shift
      sweep(a, rounds, 7)
      p b
      # A speculative sum may wrap while each checked update still fits.
      sweep([9223372036854775807, 1, -9223372036854775807], 2, -11)
      sweep([-9223372036854775808, 9223372036854775805], 2, 9223372036854775807)
    elsif mode == 1
      sweep([7, -6], rounds, 9223372036854775799)
    elsif mode == 2
      sweep([-7, 4], rounds, -9223372036854775800)
    elsif mode == 3
      sweep([-9223372036854775807, 9223372036854775806], rounds, 0)
    elsif mode == 4
      sweep([1, nil, 4], rounds, 0)
    else
      sweep([1], rounds, 0)
    end
  RUBY

  %w[none reduction all].each do |passes|
    out, status = Open3.capture2e(hgb, file, '--passes', passes, '-o', exe)
    raise out unless status.success?
    [-3, 0, 1, 2, 13].each do |n|
      args = ['0', n.to_s]
      want, ruby = Open3.capture2e('ruby', '--disable-gems', file, *args)
      got, native = Open3.capture2e(exe, *args)
      raise "#{passes} #{n}: #{got.inspect} != #{want.inspect}" unless ruby.success? && native.success? && got == want
    end
    # The first two overflow on the second sweep despite a fitting final
    # sum. The third overflows an element and the last encounters a hole.
    (1..4).each do |mode|
      out, err, status = Open3.capture3(exe, mode.to_s, '2')
      raise "#{passes} #{mode}: #{out}#{err}" if status.success? || out != "42\n" || (mode < 4 && !err.include?('integer_overflow'))
    end
    next if passes == 'none'

    # A singleton's index contribution is zero even if rounds + 1 overflows.
    max = (1 << 63) - 1
    Open3.popen2e(exe, '5', max.to_s) do |_, output, child|
      unless child.join(5)
        Process.kill('KILL', child.pid)
        raise "#{passes}: failed to fuse singleton sweeps"
      end
      got = output.read
      raise "#{passes}: #{got}" unless child.value.success? && got == "42\n0\n1\n#{max}\n"
    end
  end

  report, status = Open3.capture2e(hgb, '--inspect', '--optimizations', file, '--passes', 'reduction', '--limit', '0')
  decisions = report.lines.grep(/^reduction:\d+ .*dense array sweeps/)
  raise report unless status.success? && decisions.size == 2 && decisions.all? { |line| line.include?('disabled #') }
end
