# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-text') do |dir|
  source = File.join(dir, 'text.rb')
  path = File.join(dir, 'lines')
  File.binwrite(path, " \t\r\n\0\v\f\0\n\0é\0x\tβ a\vccc\0\r\n\t#{'界' * 20} end\nlast")
  File.write(source, <<~'RUBY')
    def append(data, tail, i, limit)
      while i < limit
        data << tail
        i += 1
      end
      puts i
      data
    end
    def rotate(s, n)
      result = ""
      i = -1
      while i < n
        result = result + s[i % s.length]
        i += 1
      end
      result
    end
    def rebound(text)
      puts text.length
      text = text + "界"
      puts text.length
    end
    def change(items)
      items[0] = "new"
      0
    end
    path = ARGV[0]
    seen = {}
    File.open(path, 'r') do |file|
      file.each_line do |line|
        words = line.strip.split(' ')
        puts words.length
        if words.length > 0
          first = words[0]
          puts words[0].length
          seen[first] = words.length
          puts seen.has_key?(first)
          puts seen[first]
        end
        raw = line.split(' ')
        puts raw.length
        if raw.length > 0
          puts raw[0].bytesize
        end
        puts line.bytesize
      end
    end
    seen.each { |key, value| puts key; puts value }
    File.open(path, 'r') do |file|
      file.each_line do |line|
        tokens = line.strip.split(' ')
        if tokens.length > 0
          puts tokens[0]
          puts tokens.length
        end
      end
    end
    File.open(path, 'r') do |file|
      file.each_line do |line|
        line = line + 'end'
        puts line
        break
      end
      file.each_line do |line|
        puts line.bytesize
      end
    end
    output = path + ".copy"
    File.open(output, 'w') do |file|
      file.puts("0123456789012345678901")
      file.puts("01234567890123456789012")
      file.puts("longer than a small string with an embedded\nnewline\n")
      file.puts("")
    end
    File.open(output, 'r') do |file|
      file.each_line do |line|
        puts line.bytesize
        puts line
      end
    end
    File.delete(output)
    fields = " α b c ".strip.split(' ')
    fields[0] = fields[-1]
    fields[3] = "tail"
    puts fields[0]
    puts fields.length
    parts = "a b c".split(' ')
    copy = parts
    copy[0] = "alias"
    puts parts[0]
    text = "α1𝄞"
    puts rotate(text, 9)
    puts rotate("abc", 5)
    alphabet = "Az09"
    buf = +""
    buf << alphabet[-1]
    buf << alphabet[5 % alphabet.length]
    other = "éλ"
    buf << other[-1]
    puts buf
    puts other.length
    changing = "xyz"
    changing = "界λ"
    buf << changing[-1]
    puts changing.length
    puts buf
    rebound(text)
    result = "start"
    saved = result
    result = result + text[-1]
    result = result + text[0]
    result = result + text[1]
    result = result + result[0]
    result = result + text
    items = ["old", "界"]
    result = result + items[change(items)]
    result = result + items[-1]
    puts saved
    puts result
    data = "ok".b
    alias_data = append(data, "λ\0", -2, 3)
    puts data.length
    alias_data << "x"
    puts data.bytesize
    puts append(data, "unused", 5, 2)
    puts append(data, "", -4, -1)
    puts append(data, "yz", -3, -1)
    puts append(data, "s界λ", 0, 37)
    puts "s界λ" * 37
    buf = +"q"
    i = 0
    while i < 3
      buf << buf
      i += 1
    end
    puts buf
    zero = "\0".b * 8192
    other = zero
    other.setbyte(-2, -1)
    puts zero.getbyte(0)
    puts zero.getbyte(-2)
    puts zero.getbyte(-1)
    puts zero.length
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', source, '--passes', passes, '--', path)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end
end
