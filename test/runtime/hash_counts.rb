# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-hash-counts') do |dir|
  source = File.join(dir, 'counts.rb')
  File.write(source, <<~'RUBY')
    class Filter
      def key?(key)
        puts key
        false
      end
    end

    def count(table, key, delta, start)
      if table.key?(key)
        table[key] += delta
      else
        table[key] = start
      end
      table.length
    end

    def change(table)
      puts "rhs"
      table["a"] = 90
      4
    end

    def alter(slots)
      slots[0] = 70
      6
    end

    def observed(key)
      puts key
      key
    end

    mode = ARGV[0].to_i
    counts = {"a" => 0, "b" => -3}
    other = counts
    puts "ready"
    if mode == 1
      other["missing"] += 1
    elsif mode == 2
      counts.each { |key, value| count(other, "missing", 2, 4) }
    elsif mode == 3
      other["missing"] = counts["missing"] + change(counts)
    elsif mode == 4
      counts["a"] = 9223372036854775807
      count(other, "a", 1, 0)
    elsif mode == 5
      other["a"] = -9223372036854775808
      counts["a"] = counts["a"] + -1
    elsif mode == 6
      slots = [9223372036854775807]
      slots[0] = slots[0] + 1
    elsif mode == 7
      sparse = [1, 2]
      sparse[1] = nil
      sparse[1] += 3
    else
      histogram = [0, 1, 2, 3]
      alias_counts = histogram
      samples = [0, 1, 2, -1, 1, -4]
      samples.each { |idx| histogram[idx] = histogram[idx] + 1 }
      puts alias_counts
      histogram[0] += alter(alias_counts)
      puts alias_counts[0]
      histogram[1] = histogram[0] + 3
      puts alias_counts[1]
      alias_counts.shift
      histogram[-1] += 2
      histogram[3000] = 8
      alias_counts[3000] = alias_counts[3000] + -5
      puts histogram[3000]
      puts alias_counts[2]
      words = ["a", "long key requiring more than twenty-three bytes", "", "b", "α", "\0b", "b", "α", ""]
      i = 0
      while i < words.length
        key = words[i]
        if counts.has_key?(key)
          counts[key] = counts[key] + 3
        else
          counts[key] = -2
        end
        i += 1
      end
      counts.each do |k, v|
        count(other, k, 7, 11)
        puts k
        puts v
        puts counts[k]
      end
      puts other["missing"].nil?
      filter = Filter.new
      if filter.key?("b")
        counts["b"] += 1
      else
        counts["b"] = 27
      end
      other[words[1]] += 5
      puts counts[words[1]]
      puts counts.key?(words[4])
      puts other["b"]
      puts other.delete("a")
      count(other, "a", 9, 0)
      if counts["a"]
        counts["a"] += 2
      else
        counts["a"] = 1
      end
      puts counts["a"]
      other[observed("a")] += change(counts)
      puts other["a"]
      counts[observed("a")] = counts[observed("b")] + change(other)
      puts counts["a"]
      key_copy = words[-1]
      if counts.key?(key_copy)
        counts[key_copy] += 1
      else
        counts[key_copy] = 8
      end
      words[-1] = "changed"
      puts "[" + key_copy + "]"
      buf = +"mutable"
      if counts.key?(buf)
        counts[buf] += 3
      else
        counts[buf] = 7
      end
      buf.setbyte(0, 77)
      puts other["mutable"]
      puts other.key?(buf)
      other.keys.each { |k| puts k }

      params = {"name" => "initial", "x" => "old"}
      aliased = params
      aliased["name"] = "replaced"
      before = params.keys
      puts params.delete("x")
      p aliased.delete("x")
      aliased["a"] = "A"
      aliased["b"] = "B"
      aliased["c"] = "C"
      puts params.key?("x")
      puts params["name"]
      wanted = ["name", "d"]
      puts params[wanted[0]]
      params["d"] = "D"
      aliased["a"] = "new A"
      puts params.delete("b")
      puts aliased.key?("b")
      puts params.length
      puts params[wanted[1]]
      before.each { |k| puts k }
      params.keys.each { |k| puts k; puts aliased[k] }
      large = {"a" => "1", "b" => "2", "c" => "3", "d" => "4", "e" => "5"}
      puts large["e"]
      row = {"id" => 9, "n" => -3}
      row["n"] += row["id"] * 2
      row["id"] = row["n"] * 2
      p row["id"]
      p row["other"]
      puts row.length
      puts row.key?("id")
      puts row.key?("other")
      names = {"first" => observed("Ada"), "last" => observed("Lovelace")}
      saved = names["last"]
      names["last"] = "Byron"
      puts names["first"]
      puts names["last"]
      puts saved
      p names["missing"]
      mixed = {"id" => 42, "state" => "initial"}
      p mixed["id"]
      mixed["state"] = 17
      p mixed["state"]
      p mixed["absent"]
      puts mixed.key?("state")
    end
    puts "done"
  RUBY

  %w[none all].each do |passes|
    exe = File.join(dir, passes)
    output, status = Open3.capture2e(hgb, source, '--passes', passes, '-o', exe)
    raise output unless status.success?

    8.times do |mode|
      actual, err, native = Open3.capture3(exe, mode.to_s, binmode: true)
      if (4..6).cover?(mode)
        # CRuby promotes, but native count entries are checked i64 values.
        next if !native.success? && actual == "ready\n"
      else
        expected, error, ruby = Open3.capture3('ruby', '--disable-gems', source, mode.to_s, binmode: true)
        raise error unless ruby.success? == mode.zero?
        next if native.success? == ruby.success? && actual == expected
      end
      raise "#{passes}, mode #{mode}: #{actual.inspect}\n#{err}"
    end
  end
end
