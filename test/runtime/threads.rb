# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-threads') do |dir|
  file = File.join(dir, 'threads.rb')
  File.write(file, <<~'RUBY')
    WORDS = ["hé", "llo", "!"]
    LABELS = (1..5).map { |i| WORDS[i % WORDS.size] }

    class Label
      attr_reader :text
      def initialize(text)
        @text = text
      end
    end

    def label(i)
      parts = ["#{i}:"]
      3.times do |j|
        parts << Label.new("#{LABELS[i] * 2}" \
                           "#{j}")
        Thread.pass
      end
      result = +""
      parts.each { |part| result << (part.is_a?(Label) ? part.text : part) }
      result << "!"
      result
    end

    threads = (1...5).map do |i|
      Thread.new(i) do |n|
        text = label(n)
        sum = 0
        text.bytesize.times do |j|
          sum += text.byteslice(j, 1).sum
        end
        [n * 1000 + sum, text.byteslice(-2, 8).sum]
      end
    end
    threads.each_with_index do |thread, index|
      first, second = thread.value
      puts "#{index}: #{first} #{second} #{thread.value[0]}"
    end
    values = Array.new(3) { |i| Thread.new(i) { |n| n * 7 } }
    puts values[-1].value
    puts ("x" * 700).sum
    puts "abc".sum(8)
    slice = "hé".byteslice(1)
    puts slice.sum(0)
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e({ 'BLOOD_THREADS' => '3' }, hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  ['a = 0; (0..1).map { |i| Thread.new(i) { |j| a = j; a } }',
   'WORDS = ["a"]; (0..1).map { |i| Thread.new(i) { |j| WORDS << "b"; j } }',
   'a = (0..2).map { |i| Thread.new(i) { |j| +"mutable" } }'].each do |bad|
    File.write(file, bad)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "accepted #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end
end
