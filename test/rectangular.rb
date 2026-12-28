# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-rectangular') do |dir|
  file = File.join(dir, 'rectangular.rb')
  exe = File.join(dir, 'rectangular')
  File.write(file, <<~'RUBY')
    i = ARGV[0].to_i
    limit = ARGV[1].to_i
    rows = ARGV[2].to_i
    cols = ARGV[3].to_i
    x = ARGV[4].to_i
    a = ARGV[5].to_i
    b = ARGV[6].to_i
    puts 17
    j = 123
    k = 456
    while i < limit
      j = rows
      until j <= 0
        k = 0
        while cols > k
          x += a
          x -= b
          k += 1
        end
        j -= 1
      end
      i += 1
    end
    puts x
    puts i
    puts j
    puts k

    # A counter first assigned in a loop remains nil on zero outer trips.
    i = 0
    y = 2
    while i < cols
      h = -1
      while h < 3
        t = 1
        while t < 4
          y += 2
          t += 1
        end
        h += 1
      end
      i += 1
    end
    puts h
    puts y

    # The outer bound changes in the leaf; the second reset and term
    # depend on their outer counter. Neither nest is rectangular.
    u = 0
    z = 10
    while u < z
      v = 0
      while v < 2
        z -= 1
        v += 1
      end
      u += 1
    end
    puts u
    puts z
    r = 0
    while r < 5
      s = r
      while s < 6
        z += r
        s += 1
      end
      r += 1
    end
    puts z
  RUBY

  min = -(1 << 63)
  max = -min - 1
  good = [[-3, 4, 3, 2, -5, 7, 9], [3, 3, 2, 1, max, 1, 1], [2, 5, -1, 2, min, -1, 0],
          [0, 2, 2, 0, max, 1, 0], [0, 1, 1, 1, max, min, 0], [0, 1, 1, 2, min, max, 0]]
  # A cancelling pair, overflow only in the final visit's first prefix,
  # and a translation whose skipped magnitude overflows even u64.
  bad = [[0, 2, 2, 1, max, 1, 1], [0, 2, 2, 1, max - 7, 5, 4],
         [0, 2, 2, 1, min + 7, -5, -4], [0, 2, 3, 1, min, max, 0]]
  %w[none reduction all].each do |passes|
    out, status = Open3.capture2e(hgb, file, '--passes', passes, '-o', exe)
    raise out unless status.success?
    good.each do |values|
      args = values.map(&:to_s)
      expected, ruby = Open3.capture2e('ruby', '--disable-gems', file, *args)
      actual, native = Open3.capture2e(exe, *args)
      raise "#{passes} #{values}: #{actual.inspect} != #{expected.inspect}" unless ruby.success? && native.success? && actual == expected
    end
    bad.each do |values|
      out, err, status = Open3.capture3(exe, *values.map(&:to_s))
      raise "#{passes} #{values}: #{out}#{err}" unless !status.success? && out == "17\n" && err.include?('integer_overflow')
    end
    next if passes == 'none'

    # Neither a zero net translation nor a zero inner width may trap on
    # an unrepresentable product of the enclosing trip counts.
    [[1, 1, min, 1, 0, max], [2, 1, 23, 7, 7, 23], [2, 0, max, 1, 0, max]].each do |rows, cols, seed, a, b, result|
      args = [min, max, rows, cols, seed, a, b].map(&:to_s)
      Open3.popen2e(exe, *args) do |_, output, child|
        unless child.join(5)
          Process.kill('KILL', child.pid)
          raise "#{passes}: failed to reduce #{args}"
        end
        actual = output.read
        expected = [17, result, max, 0, cols, cols.zero? ? nil : 3, 2 + 24 * cols, 4, 2, 32].join("\n") + "\n"
        raise "#{passes}: #{actual.inspect} != #{expected.inspect}" unless child.value.success? && actual == expected
      end
    end
  end

  report, status = Open3.capture2e(hgb, '--inspect', '--optimizations', file, '--passes', 'reduction', '--limit', '0')
  decisions = report.lines.grep(/^reduction:\d+ .*rectangular nest/)
  raise report unless status.success? && !decisions.empty? && decisions.all? { |line| line.include?('disabled #') }
end
