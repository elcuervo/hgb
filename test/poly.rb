# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-poly') do |dir|
  file = File.join(dir, 'poly.rb')
  File.write(file, <<~'RUBY')
    class Box
      attr_accessor :item
      def initialize
        @item = 'initial'
      end
      def replace(value)
        @item = value
      end
    end
    def describe(value)
      if value.is_a?(String)
        return value
      end
      if value.is_a?(Integer)
        return (value + 1).to_s
      end
      if value.is_a?(Array)
        value.push(9)
        return "size=" + value.length.to_s
      end
      'other'
    end
    def update(box, input)
      previous = box.item
      box.replace(input)
      puts describe(previous)
      describe(box.item)
    end
    box = Box.new
    puts update(box, -5)
    a = [3, 4]
    puts update(box, a)
    p a
    puts update(box, 'café')
    box.item = 7
    value = box.item
    puts value.is_a?(Integer) ? value * 2 : 0
    puts value.is_a?(Array)
    puts "integer=#{value}" if value.is_a?(Integer)
    local = [2]
    local = 'changed' if value.is_a?(String)
    puts local.is_a?(String)
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  ['v.is_a?(Integer); v + 1', 'if v.is_a?(String); return v + 1; end; 0',
   'if v.is_a?(Array); return v.size; end; v.size', 'v.is_a?(Float)',
   'v.is_a?(String); v.split(" ")', '1.is_a?(Integer); v',
   'if v.is_a?(String); v = 2; end; 0'].each do |body|
    File.write(file, "def f(v); #{body}; end\nf(4)\nf('bad')\n")
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "accepted #{body}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end
end
