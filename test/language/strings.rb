# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-strings') do |dir|
  file = File.join(dir, 'text.rb')
  File.write(file, <<~'RUBY')
    $counter = 0
    LABEL = 'λ:🌲'
    def step(n)
      $counter = $counter * 2 + n
      $counter
    end
    def unpack(text)
      puts text[0]
      puts text[-1]
      puts text[-3, 2]
      puts text[1, 9223372036854775807]
      puts text[text.length, 4].length
      puts text[0, 0].length
      p text.bytes
      puts text[1] >= '0' && text[1] <= '9'
      text[1, 2]
    end
    def touched(v)
      step(1)
      v
    end
    class Rotator
      def initialize
        @word = 'éèx'
      end
      def change
        @word = 'abc'
        0
      end
      def first
        @word[change] == 'a'
      end
    end
    puts Rotator.new.first
    text_copy = 'z'
    saved = text_copy
    4.times { text_copy = text_copy + text_copy }
    puts saved
    puts text_copy
    puts LABEL[0] == 'x'
    puts LABEL[-2] == ':'
    out = +""
    letters = ["a", "é🌲", ""]
    out << LABEL[0] << LABEL[1] << LABEL[-1]
    puts out
    puts letters[-2].length
    puts letters[2].length
    cache = {"first" => 42, "second" => "value", "third" => 3}
    alias_cache = cache
    count = 0
    3.times do
      key = +"first"
      val = cache.delete(key)
      count += val
      cache[key] = val
    end
    p count
    alias_cache.keys.each { |name| puts name }
    p cache.delete("second")
    p alias_cache["first"]
    p cache.delete("missing")
    missing = +"absent"
    dropped = cache.delete(missing)
    cache[missing] = dropped
    p cache.key?(missing)
    p cache[missing].nil?
    p cache["first"] == 42
    p cache["first"] == "42"
    p cache.length
    key = +"qx"
    cache[key] = 12
    key.setbyte(1, 121)
    p cache.key?(key)
    p cache["qx"]
    cache[key] = key.setbyte(1, 122)
    p cache["qz"]
    p cache["qy"]
    work = {"x" => 1, "b" => 2, "c" => 3}
    p work.delete("x")
    p work.delete("x")
    work.each { |k, n| puts k; p n }
    words = {"x" => "old"}
    p words.delete("x")
    p words.delete("x")
    puts unpack(LABEL)
    puts unpack('a2b')
    puts step(9)
    map = { 'α' => touched('first'), 'b' => touched('second') }
    map['α'] = 'replaced'
    puts map.has_key?('α')
    puts map['α']
    puts map.length
    keys = map.keys
    puts keys[0]
    puts keys[1]
    puts $counter
    other = {}
    other['word'] = 'first'
    other['word'] = 'second'
    puts other['word']
    sizes = { 'x' => 17, 'y' => 13 }
    sizes['x'] += 9
    puts sizes['x']
    p sizes['missing']
    def lookup(words, index)
      words[index]
    end
    def display(value)
      return "missing" if value.nil?
      value
    end
    items = ["tea", "coffee"]
    p items[3]
    p items[-2]
    p items[-3]
    p items[-9223372036854775808]
    p items[9223372036854775807]
    missing_word = lookup(items, 2)
    p missing_word
    p missing_word == nil
    p nil != items[0]
    p missing_word == ""
    p items[1] == "coffee"
    p items[1] != items[-1]
    p !missing_word
    p missing_word || "fallback"
    p display(missing_word)
    p display("present")
    print missing_word
    puts "result:#{missing_word}:#{items[0]}"
    p missing_word.to_s
    p missing_word.to_i
    missing_word = ""
    p missing_word || "fallback"
    p missing_word.nil?
    p "a,b".split(",")[2]
    vars = {"a" => ""}
    p vars["missing"]
    p vars["a"]
    vars["b"] = "two"
    vars["c"] = "three"
    vars["d"] = "four"
    vars["e"] = "five"
    p vars["missing"].nil?
    puts vars["e"]
    suffix = vars["b"]
    output = ""
    3.times do |i|
      output = output + suffix
    end
    puts output
    repeated = [items[0] * 2, items[-1], items[1] * 3]
    puts repeated[0]
    puts repeated[1]
    puts repeated[2]
    seq = ['abc', 'abc']
    alias_seq = seq
    seq[-1] = 'é'
    alias_seq[2] = 'third'
    puts seq[1]
    puts seq[2]
    puts seq[0]
    parts = 'left:right'.split(':')
    parts[0] = parts[-1]
    puts parts[0]
    puts " \t x \n\0".strip
    p "quoted \" \\ \n\t\r\0"
    text = +"αbeta"
    puts text[0]
    puts text[1, 2]
    old = text.bytes
    text.setbyte(-1, 90)
    p old
    p text.bytes
    puts 'abc'.b[-1]
    puts 'abc'.b[1, 2]
    puts "a\0b"[1].bytesize
    puts "𝄞x"[-2, 1]
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  File.write(file, <<~'RUBY')
    mode = ARGV[0].to_i
    text = "éx"
    if mode == 0
      puts text[2]
    elsif mode == 1
      puts text[-3]
    elsif mode == 2
      puts text[0, -1]
    elsif mode == 3
      puts text[3, 0]
    elsif mode == 4
      puts text.b[0]
    else
      parts = {"field" => "value"}
      missing = parts["absent"]
      output = "never"
      output = output + missing
      puts output
    end
  RUBY
  exe = File.join(dir, 'trap')
  out, status = Open3.capture2e(hgb, file, '-o', exe)
  raise out unless status.success?

  6.times do |mode|
    out, err, status = Open3.capture3(exe, mode.to_s)
    raise "#{mode}: #{out}#{err}" if status.success? || !out.empty?
  end

  ['puts $unknown', '$n = "text"', 'h = {1 => "x"}', 'h = {"x" => 1, "y" => true}',
   'puts "x"[true]', 'puts "x"[2, false]', 'a = ["x"]; a[0] = 7'].each do |bad|
    File.write(file, bad)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "accepted #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end
end
