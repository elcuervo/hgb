# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-float-reads') do |dir|
  source = File.join(dir, 'reads.rb')
  exe = File.join(dir, 'reads')
  File.write(source, <<~'RUBY')
    class Samples
      def initialize(data)
        @data = data
      end
      def covers?(i, x)
        @data[i] <= x && x <= @data[i + 1]
      end
      def replace(other)
        @data = other
        true
      end
      def changing?(i, x, other)
        x >= @data[i] && replace(other) && x <= @data[i + 1]
      end
    end

    def outside?(a, i, x)
      x < a[i] || a[i + 1] < x
    end

    a = [1.0, 3.0, 5.0]
    s = Samples.new(a)
    p s.covers?(0, 2.0), s.covers?(-2, 4.0)
    # The last element can short-circuit a missing second read.
    p s.covers?(2, 4.0), outside?(a, 2, 4.0)
    a[0] = 8.0
    p s.covers?(0, 2.0), s.covers?(-1, 6.0)
    p s.changing?(1, 4.0, [1.0, 2.0, 3.0]), s.covers?(0, 1.5)
    a = Array.new(2, 0.0)
    i = 0
    x = 0.0 / 0.0
    p x < a[i] || x >= a[i + 1]
    p s.covers?(Integer(ARGV[0] || 0), 3.0)
  RUBY

  %w[none all].each do |passes|
    out, status = Open3.capture2e(hgb, '--diff', source, '--passes', passes)
    raise "#{passes}: #{out}" unless status.success?
  end
  out, status = Open3.capture2e(hgb, source, '-o', exe)
  raise out unless status.success?
  %w[2 -4].each do |i|
    _, err, status = Open3.capture3(exe, i)
    raise "missing bounds check at #{i}: #{err}" if status.success? || !err.include?('blood trap')
  end
end
