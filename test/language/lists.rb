# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-lists') do |dir|
  source = File.join(dir, 'lists.rb')
  File.write(source, <<~'RUBY')
    def transfer(first, last)
      original = (first..last).to_a
      source = original.dup
      dest = Array.new
      while (not source.empty?)
        dest.push(source.shift)
      end
      while (not dest.empty?)
        source.push(dest.pop)
      end
      original.reverse!
      if original != source
        return -1
      end
      source.length
    end

    def drain_front(items)
      items.shift
    end

    mode = ARGV[0].to_i
    puts "ready"
    if mode == 0
      p transfer(-15, 22)
      p transfer(3, -4)
      src = [5, 4, 3]
      src[6] = 2
      from = src
      dst = []
      to = dst
      until src.empty?
        dst << src.pop
      end
      p from
      p to
      src.push(9)
      while !dst.empty?
        src.push(dst.shift)
      end
      p from
      p to
      p (-4...-1).to_a
      p (-1..-1).to_a
      p (3...3).to_a
      p (5...-1).to_a
      p (-9223372036854775808..-9223372036854775807).to_a
      p (9223372036854775806..9223372036854775807).to_a

      empty = []
      p empty.shift
      p empty.pop
      p empty.reverse!
      p empty.empty?
      empty << nil
      p empty.empty?
      p empty.pop
      p empty.empty?

      queue = [0, nil, -1, 3, nil]
      same = queue
      i = 0
      while i < 37
        same.push(queue.shift)
        i += 1
      end
      p queue
      copy = queue.dup
      same[0] = 8
      p drain_front(queue)
      p same[0]
      p queue[-1]
      reversed = same.reverse!
      reversed[-1] = 41
      p queue
      p copy
      p same == reversed
      p copy != same
      p copy.reverse!.pop
      p copy

      sparse = [12, nil, 4]
      sparse[9] = 8
      sparse[7] = -5
      sparse.shift
      sparse[-3] += 2
      dense = [nil, 4, nil, nil, nil, nil, -3, nil, 8]
      p sparse == dense
      p dense == sparse
      snapshot = sparse.dup
      p sparse.reverse!
      p sparse.shift
      p sparse.pop
      sparse[0] = 9
      sparse[1] = nil
      sparse[2] = 11
      sparse << nil
      p sparse
      p snapshot == dense
      snapshot[4] = 0
      p snapshot != dense
      snapshot[4] = nil
      p snapshot == dense
      p snapshot.pop
      p snapshot != dense
      snapshot << 8
      p snapshot == dense
      blanks = Array.new(9)
      blanks[1] = 4
      blanks[6] = -3
      blanks[8] = 8
      p blanks == snapshot
      blanks[3] = 1
      p blanks == snapshot
      blanks[3] = nil
      blanks[6] = nil
      blanks[5] = -3
      p blanks == snapshot
    elsif mode == 1
      a = []
      p a.shift + 1
    elsif mode == 2
      a = [7, nil]
      p a.pop * 2
    elsif mode == 3
      a = [7, 8]
      other = a
      p other.shift
      a[-2] = 3
    elsif mode == 4
      p (-9223372036854775808..9223372036854775807).to_a.length
    else
      a = [1, nil, 3]
      a[mode] = 11
      b = a.dup
      b.reverse!
      p b.length
      p b[0]
      p b[-3]
      p b[-1]
      b.reverse!
      p b == a
      p a.shift
      p b != a
      p b.shift
      p b == a
      p b.pop
      p a.pop
      p a == b
      b[-1] = 9
      p a == b
    end
    puts "done"
  RUBY

  %w[none all].each do |passes|
    exe = File.join(dir, passes)
    output, status = Open3.capture2e(hgb, source, '--passes', passes, '-o', exe)
    raise output unless status.success?

    [0, 1, 2, 3, 37].each do |mode|
      expected, error, ruby = Open3.capture3('ruby', '--disable-gems', source, mode.to_s)
      raise error unless ruby.success? == (mode == 0 || mode == 37)

      actual, err, native = Open3.capture3(exe, mode.to_s)
      next if native.success? == ruby.success? && actual == expected

      raise "#{passes} mode #{mode}: #{actual.inspect} != #{expected.inspect}\n#{err}"
    end

    # Never ask CRuby to materialize a full-width range or a near-limit gap.
    output, err, status = Open3.capture3(exe, '4')
    raise "#{passes} range overflow: #{output.inspect}\n#{err}" if status.success? || output != "ready\n"

    index = (2**63 - 1) / 8 - 1
    output, err, status = Open3.capture3(exe, index.to_s)
    expected = "ready\n#{index + 1}\n11\n3\n1\ntrue\n1\ntrue\n1\ntrue\n11\n11\ntrue\nfalse\ndone\n"
    raise "#{passes} large gap: #{output.inspect}\n#{err}" unless status.success? && output == expected
  end
end
