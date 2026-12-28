# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-csv') do |dir|
  source = File.join(dir, 'csv.rb')
  File.write(source, <<~'RUBY')
    def field(out, text, first)
      out << ',' unless first
      if text.include?(',') || text.include?('"')
        out << '"' << text.gsub('"', '""') << '"'
      else
        out << text
      end
    end

    def row(parts)
      out = +""
      parts.each_with_index { |s, i| field(out, s, i == 0) }
      out
    end

    words = %w[one two\ words 中 [x]]
    rows = []
    7.times do |i|
      parts = [words[i % 4], "q\"#{i % 3}", "#{words[0]}, #{i + 2}", words[2] * 2]
      rows << row(parts)
    end
    rows.each_with_index { |line, i| line << ":#{i}\n" }
    puts rows.size
    print rows[-1]
    saved = rows[2]
    refs = [saved]
    refs.push(rows[1])
    refs[-1] = rows[2]
    refs[1] << 'shared'
    print saved
    print rows[2]
    print 37
    puts
    text = 'é:🌲:ç'
    p text.index(':')
    p text.index(':', 2)
    p text.index(':', -2)
    p text.index('', 5)
    p text.index('', 6)
    p text.index('é', -6)
    p text.index('z')
    p text.b.index(':', 3)
    colon = text.index(':')
    puts text[0, colon] if colon != nil && colon > 0
    puts text.gsub('', '-')
    puts text.gsub(':', '<\&>')
    puts "#{"nested #{3 + 4}"}:#{text.index('z')}:\#{literal}"
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', source, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  ['puts "a".index(1)', 'puts "a".index("a", false)', 'puts "a".gsub("a")',
   'a = [+"a"]; a << "b"', 'a = []; a << +"x"; a[0] = 1'].each do |bad|
    File.write(source, bad)
    out, status = Open3.capture2e(hgb, '--check', source)
    raise "accepted #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{source}:")
  end
end
