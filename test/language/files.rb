# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-file') do |dir|
  source = File.join(dir, 'io.rb')
  input = File.join(dir, 'input')
  output = File.join(dir, 'output')
  File.binwrite(input, "é\r\n\n last line")
  File.write(source, <<~'RUBY')
    path = ARGV[0]
    copy = ARGV[1]
    n = 0
    File.open(path, 'r') do |f|
      f.each_line do |s|
        puts s.bytesize
        break
      end
      f.each_line do |line|
        n += 1
        puts line.strip
      end
    end
    puts n
    i = 0
    while i < 2
      File.open(copy, 'w') do |writer|
        j = 0
        while j < 3
          writer.puts("α " + i.to_s + " " + j.to_s)
          j += 1
        end
        writer.puts("\n")
        writer.puts("")
      end
      i += 1
    end
    tally = {}
    File.open(copy, 'r') do |f|
      f.each_line do |line|
        puts line.bytesize
        fields = line.strip.split(' ')
        next if fields.length == 0
        key = fields[0]
        tally[key] = (tally[key] || 0) + 1
        puts fields[1]
      end
    end
    puts tally['α']
    File.delete(copy)
    puts 'done'
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', source, '--passes', passes, '--', input, output)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby') && !File.exist?(output)
  end

  ['File.open("x", "w") { |f| f.each_line { |l| puts l } }',
   'File.open("x", "r") { |f| f.puts("bad") }', 'File.open("x", "r") { |f| puts f }',
   'File.open("x", "w") { |f| f.puts(1) }', 'File.delete(123)',
   'File.open("x", "a") { |f| f.puts("bad") }'].each do |bad|
    File.write(source, bad)
    out, status = Open3.capture2e(hgb, '--check', source)
    raise "accepted #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{source}:")
  end

  File.write(source, 'File.open("missing", "r") { |f| f.each_line { |line| puts line } }')
  out, status = Open3.capture2e(hgb, source, '--target', 'wasi', '-o', File.join(dir, 'io.wasm'))
  raise out if status.success? || !out.include?('does not support File')
end
