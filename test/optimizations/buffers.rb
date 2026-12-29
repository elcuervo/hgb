# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-buffers') do |dir|
  source = File.join(dir, 'buffers.rb')
  File.write(source, <<~'RUBY')
    class Packet
      attr_reader :data
      def initialize(n)
        @data = "\0".b * n
        @data.setbyte(-1, 258)
      end
      def self.read(s, i) = s.getbyte(i)
      def read(i)
        Packet.read(@data, i)
      end
    end

    def grow(s, tail)
      s << tail
    end

    mode = ARGV[0].to_i
    puts "ready"
    s = +"ab"
    if mode == 1
      s.setbyte(-3, 1)
    elsif mode == 2
      s.setbyte(2, 1)
    elsif mode == 3
      puts s * -1
    elsif mode == 4
      puts s * 9223372036854775807
    elsif mode == 5
      raw = "é".b
      raw << "界"
    elsif mode == 6
      puts "界".start_with?("é".b)
    elsif mode == 7
      raw = "é".b
      raw << "before #{s}界"
    elsif mode == 8
      raw = "é".b
      raw << "aλ".gsub("a", "")
    elsif mode == 9
      part = "λ"
      puts "x#{part * -1}y"
    else
      literal = "aé界𝄞\0"
      puts literal.length
      puts literal.bytesize
      puts literal.getbyte(-1)
      puts literal.getbyte(1)
      puts literal.getbyte(11).nil?
      puts literal.start_with?("aé")
      puts literal.start_with?("aé".dup)
      puts literal
      puts "done\n"
      puts "" * 9223372036854775807
      puts "ab" * 0
      putc ""
      putc "界x"
      putc "界x".b
      putc literal.dup

      packet = Packet.new(4)
      data = packet.data
      puts packet.read(-1)
      puts data.setbyte(-4, -1)
      puts packet.read(0)
      copy = data.dup
      copy.setbyte(0, 42)
      puts data
      puts copy
      puts data.getbyte(-5).nil?
      puts data.getbyte(4).nil?
      puts data.getbyte(-9223372036854775808).nil?
      puts data.getbyte(9223372036854775807).nil?
      puts data.getbyte(1).to_i
      puts data.getbyte(10).to_i

      alias_s = grow(s, "\0é")
      alias_s << alias_s
      alias_s << literal.dup
      puts s
      puts s.bytesize
      puts s.length
      puts s.start_with?("ab\0")
      puts s.start_with?("ab\0".b)
      puts s.start_with?("aé".dup)
      puts s.start_with?(s)
      puts s.start_with?("")
      puts s.start_with?(s * 2)
      binary = s.b
      s.setbyte(0, 65)
      puts binary.getbyte(0)
      puts binary.length
      puts binary.dup.length
      puts (binary * 3).length
      puts (literal * 3).length
      puts (literal * 3).bytesize
      ascii = "ok".b
      ascii << "é"
      puts ascii.length
      puts ascii.bytesize

      broken = "é".dup
      broken.setbyte(1, 65)
      puts broken.length
      puts broken
      prefix = +"x"
      prefix.setbyte(0, 195)
      puts "é".start_with?(prefix)
      puts broken.start_with?(prefix)
      puts broken.setbyte(-1, 425)
      puts broken.length
      puts broken
    end
    puts "finished"
  RUBY

  # Compare raw bytes: stdout includes NULs and deliberately invalid UTF-8.
  %w[none all].each do |passes|
    exe = File.join(dir, passes)
    output, status = Open3.capture2e(hgb, source, '--passes', passes, '-o', exe)
    raise output unless status.success?

    10.times do |mode|
      expected, ruby_err, ruby = Open3.capture3('ruby', '--disable-gems', source, mode.to_s, binmode: true)
      raise ruby_err unless ruby.success? == mode.zero?

      actual, err, native = Open3.capture3(exe, mode.to_s, binmode: true)
      next if native.success? == ruby.success? && actual == expected

      raise "#{passes} mode #{mode}: #{actual.inspect} != #{expected.inspect}\n#{err}"
    end
  end
end
