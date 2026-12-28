# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-selectors') do |dir|
  file = File.join(dir, 'selectors.rb')
  File.write(file, <<~'RUBY')
    def mark(s)
      print s
      s
    end
    def normalize(s, chars)
      fields = s.strip(chars).split(' ')
      puts fields[0]
      puts fields.length
    end
    normalize("##alpha beta ##", "#")
    p "abcd123abc".strip("a-z", "^d", "abc"), "llo".strip("lo", "l")
    p "hello".strip("^o"), "hello".lstrip("e-h"), "hello".rstrip("l-o")
    p "abcdefgh".strip("e-fha-c"), "hello".strip(""), "".strip("a-z")
    p "^abc^".strip("^"), "a-b".lstrip("a\\-b"), "--abc--".strip("-a")
    p "^x^".rstrip("\\^"), "\\x\\".strip("\\\\"), "\\y\\".strip("\\")
    p "\0abc\0".strip("\0"), "\0abc\0".strip("a-c"), "-x-".strip("x-")
    p "哥哥我倒".lstrip("哥"), "四月".rstrip("月"), "αβ日γ".strip("α-γ")
    p "éĀxÿ".strip("é-Ā"), "世x世".strip("世", "^月"), "世x世".strip("^月", "世")
    p "𐀀𐀁X𐀂".strip("𐀀-𐀂", "^𐀁"), "αβxγ".strip("α-γ", "αβ", "^γ")
    p mark("abc").strip(mark("ac"), mark("bc"))
    p mark("hello").start_with?(mark("h"), mark("z")), mark("ok").end_with?(mark("k"), mark("no"))
    p mark("empty").start_with?(), "".end_with?, "hello".start_with?, "".end_with?("")
    p "hello".to_s.start_with?("x", "y", "he", "z"), "hello".to_s.end_with?("x", "y", "llo", "z")
    p "céréale".to_s.start_with?("cér"), "céréale".end_with?("réale"), "test".to_s.to_s
    p "é".start_with?("é", "界".b), "é".end_with?("é", "界".b)
    s = +"αxβ"
    copy = s.strip("αβ".dup)
    copy.setbyte(0, 121)
    puts s
    puts copy
    puts s.lstrip("α")
    puts s.rstrip("β")
    puts s.strip
    p s.start_with?("a", "α".dup), s.end_with?("b", "β".dup), s.end_with?(s)
    suffix = +"x"
    suffix.setbyte(0, 169)
    p "é".end_with?(suffix), "é".b.end_with?(suffix.b)
    puts "éxé".b.strip("é".b)
    def change(s)
      s.setbyte(0, 97)
      "z"
    end
    value = +"bc"
    p value.start_with?("a", change(value))
    pattern = +"bc"
    p "abc".end_with?(pattern, change(pattern))
    def strip(label); label + "!"; end
    class Custom
      def inherited; strip("ok"); end
    end
    p Custom.new.inherited
    class Overrides
      def strip(a, b); a + b; end
      def start_with?; 123; end
      def end_with?(a, b); b; end
    end
    p Overrides.new.strip(1, 2), Overrides.new.start_with?, Overrides.new.end_with?(3, 4)
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  exe = File.join(dir, 'invalid')
  File.write(file, <<~'RUBY')
    def bad(pattern)
      puts pattern
      pattern
    end
    puts "".strip(bad("^z-a"), bad("x"))
  RUBY
  out, status = Open3.capture2e(hgb, file, '-o', exe)
  raise out unless status.success?
  out, err, status = Open3.capture3(exe)
  raise "#{out}#{err}" if status.success? || out != "^z-a\nx\n" || !err.include?('blood trap')

  ['"a".strip(1)', '"a".rstrip("a", nil)', '"a".lstrip(x: "a")',
   '"a".start_with?(1)', '"a".end_with?("x", [])'].each do |bad|
    File.write(file, bad)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "accepted #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end
end
