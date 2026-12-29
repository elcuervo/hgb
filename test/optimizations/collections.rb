# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-collections') do |dir|
  source = File.join(dir, 'collections.rb')
  File.write(source, <<~'RUBY')
    def show_parts(text, delimiter)
      parts = text.split(delimiter)
      puts parts.length
      i = 0
      while i < parts.length
        puts "[" + parts[i] + "]"
        i += 1
      end
      i
    end

    def tally(words)
      counts = {}
      i = 0
      while i < words.length
        word = words[i]
        if counts.has_key?(word)
          counts[word] = counts[word] + 1
        else
          counts[word] = 1
        end
        i += 1
      end
      counts
    end

    def insert(table)
      table["new key"] = 9
      table
    end

    def print_pairs(table)
      table.each { |key, value| puts key + ": " + value.to_s }
      table.length
    end

    mode = ARGV[0].to_i
    words = ["z", "α", "z"]
    other = words
    other << ""
    words.push("\0end")
    counts = tally(other)
    same = counts
    puts "ready"
    if mode == 1
      counts.each do |k, v|
        puts k
        insert(same)
      end
    elsif mode == 2
      counts.each do |k, v|
        same.each { |x, y| break }
        insert(counts)
      end
    elsif mode == 3
      puts counts["missing"] + 1
    elsif mode == 4
      puts words[words.length].length
    elsif mode == 5
      puts words[-9223372036854775808].length
    elsif mode == 6
      empty = ",,,".split(",")
      puts empty[-1].length
    else
      show_parts("", ",")
      show_parts(",,,", ",")
      show_parts(",a,,界,  ,,,", ",")
      show_parts("::::a::::b::::", "::")
      show_parts("aaaaa", "aa")
      show_parts("a界b界界", "界")
      show_parts("a\0\0b\0", "\0")
      show_parts(" \t\ra\f\vb\n c\u00a0d  ", " ")
      show_parts(" \t\v ", " ")
      show_parts("𝄞é界", "")
      show_parts("", "")
      show_parts("no separator here", "-")
      show_parts("a long field with more than twenty-three bytes|x|", "|")
      fields = "x| -12rest|tail||".split("|")
      puts fields[-3]
      puts fields[1].to_i
      puts fields[-1]
      puts fields.length
      more = []
      more.push(fields[0])
      more.push(words[-2])
      more << more[0]
      puts print_pairs(tally(more))
      puts counts.key?("z")
      puts counts.has_key?("missing")
      puts counts["missing"].nil?
      puts counts["missing"].to_s + "!"
      snapshot = same.keys
      same["z"] = -7
      counts["a"] = 0
      puts counts.key?("a")
      puts counts["a"].nil?
      puts print_pairs(counts)
      puts snapshot.length
      puts snapshot[-1]
      snapshot.push("not in table")
      puts counts.key?("not in table")
      counts.each do |key, value|
        same["a"] = 13
        same[key] = value + 1
        puts value
      end
      counts.each { |key, value| break }
      insert(same)
      puts print_pairs(counts)
      many = {}
      many.each { |key, value| raise "unexpected entry" }
      i = 0
      while i < 70
        many["a key long enough to require storage " + i.to_s] = i
        i += 1
      end
      keys = many.keys
      i = 0
      while i < keys.length
        puts many[keys[i]]
        i += 1
      end
    end
    puts "done"
  RUBY

  %w[none all].each do |passes|
    exe = File.join(dir, passes)
    output, status = Open3.capture2e(hgb, source, '--passes', passes, '-o', exe)
    raise output unless status.success?

    7.times do |mode|
      expected, error, ruby = Open3.capture3('ruby', '--disable-gems', source, mode.to_s, binmode: true)
      raise error unless ruby.success? == mode.zero?

      actual, err, native = Open3.capture3(exe, mode.to_s, binmode: true)
      next if native.success? == ruby.success? && actual == expected

      raise "#{passes} mode #{mode}: #{actual.inspect} != #{expected.inspect}\n#{err}"
    end
  end
end
