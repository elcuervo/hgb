# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-records') do |dir|
  file = File.join(dir, 'records.rb')
  File.write(file, <<~'RUBY')
    def note(log, n)
      log << n
      n
    end
    def show(buf, row)
      buf << row[:name] << '=' << row[:value].to_s
    end
    class Line
      attr_reader :text
      def initialize = @text = +''
    end

    log = []
    rows = (note(log, -2)...note(log, 2)).map do |i|
      { name: "r#{i}", value: note(log, i * 3) }
    end
    rows << { :value => note(log, 7), name: note(log, 8).to_s }
    p log
    puts rows[0][:name]
    puts rows[-1][:name]
    puts rows.sum { _1[:value] }
    puts rows.count { _1[:value] < 0 }
    lines = []
    rows.each_with_index do |row, i|
      line = Line.new
      show(line.text, row)
      lines << line if i.even?
    end
    lines.each_with_index { |line, i| line.text << i.to_s }
    puts lines.sum { |line| line.text.bytesize }
    puts (4..3).map { |i| note(log, i) }.size
    p (9223372036854775806..9223372036854775807).map { _1 }
    p log
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  ['r = {x: 1}; puts r[:y]', 'r = {x: 1}; puts r.x', 'r = {x: 1, x: 2}',
   'r = {x: 1}; r[:x] = 2', 'd = {"x" => 1}; puts d[:x]', 'r = [{x: 1}, {y: 2}]',
   'r = (1..."2").map { _1 }', 'puts [{x: "a"}].sum { _1[:x] }'].each do |bad|
    File.write(file, bad)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "accepted #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end
end
