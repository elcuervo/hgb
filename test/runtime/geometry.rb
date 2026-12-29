# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-geometry') do |dir|
  file = File.join(dir, 'geometry.rb')
  File.write(file, <<~'RUBY')
    Entry = Struct.new(:value)
    def label(n)
      'id=' + n.to_s
    end
    def step
      100
    end
    class Trail
      attr_reader :points, :labels
      def initialize(count)
        @points = []
        @labels = []
        @entries = []
        @n = 0
        count.times { add }
        @labels.push(label(@n))
      end
      def add
        @n += step
        @points << @n * 0.5 << Math::PI
      end
      def step
        1
      end
      def crosses?(x)
        (@points[0] > x) != (@points[2] > x)
      end
      def mark(n)
        while n > 0
          @labels.push(label(n))
          n -= 1
        end
      end
      def record(n)
        if n > 0
          @entries.push(Entry.new(n))
        end
      end
    end
    trail = Trail.new(2)
    p trail.points, trail.crosses?(0.75), trail.crosses?(0.1) == false
    p(trail.mark(1), trail.labels[0], trail.labels[1])
    p trail.record(0).nil?, trail.record(9)[0].value
    p trail.points, trail.add
    p trail.add, trail.add if false
    p trail.points.length
  RUBY
  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', file, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success? && out.include?('native output matches CRuby')
  end

  ['a = []; a << 1.5 << 2', 'p true < false',
   'class A; def initialize; return 1; end; end',
   'class A; def initialize; @x = 1; end; def add; @x.push(2); end; end'].each do |bad|
    File.write(file, bad)
    out, status = Open3.capture2e(hgb, '--check', file)
    raise "accepted #{bad}: #{out}" unless status.exitstatus == 1 && out.include?("#{file}:")
  end
end
