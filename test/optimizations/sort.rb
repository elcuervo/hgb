# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
load(ARGV[1] || File.expand_path('../../bench/harnesses/spinel.rb', __dir__))
reference = { stdout: "n=2 checksum=8\nn=3 checksum=12\ndone\n", stderr: "n=2\t2.1 ms\nn=3\t3.0 ms\n" }
report = "n=2\t0.015 ms\nn=3\t1e-3 ms\n"
raise unless variable_timing?('bm_sort_by.rb', reference, report)
raise if variable_timing?('bm_other.rb', reference, report)
[report.lines.reverse.join, report.lines.first, report.chomp, "#{report}warning\n",
 report.sub('0.015', '-1'), report.sub('0.015', '1e999'), report.sub('ms', 's')].each do |invalid|
  raise "accepted #{invalid.dump}" if variable_timing?('bm_sort_by.rb', reference, invalid)
end
Dir.mktmpdir('hgb-sort') do |dir|
  source = File.join(dir, 'sort.rb')
  exe = File.join(dir, 'sort')
  File.write(source, <<~'RUBY')
    def key(log, n)
      log << n
      n % 3
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def report(value)
      $stderr.puts "rounded=#{value.round(4)}\n"
    end

    values = [5, 3, -1, 4, 0, 2, -2, -3]
    log = []
    offset = 8
    result = values.sort_by do |n|
      group = key(log, n)
      offset - group
    end
    p result
    result[0] = 99
    p values
    p [].sort_by { key(log, 90) }
    p [8].sort_by { key(log, 8) }
    p log
    $calls = 0
    seen = []
    p values.sort_by { |n| $calls += 1; seen << n; n % 2 }
    p $calls
    p seen
    p values.sort_by { -_1 }.sort_by { _1 % 2 }
    p [nil, -1, 0, nil, 1].sort_by { _1 || 0 }
    p [9223372036854775807, 0, -9223372036854775808].sort_by { _1 }
    mixed = Array.new(2048) { (_1 % 103 - 51) * 65536 }
    mixed[1] = -9223372036854775808
    mixed[2] = 9223372036854775807
    p mixed.sort_by { _1 }
    p mixed[1]
    p Array.new(1024, -2).sort_by { _1 }[512]

    start = now
    ordered = Array.new(512) { 511 - _1 }.sort_by { _1 }
    elapsed = now - start
    puts ordered[0]
    puts ordered[-1]
    puts elapsed > 0.0
    p report(12.34565)
    $stderr.puts
    $stderr.puts(1.005.round(2), (-1.045).round(2), false, nil, "end\n")
    $stderr.puts [3, nil, 1]
    puts (-1.5).round
    puts 4.5.round(0)
    puts (-150.5).round(-2)
    puts (-0.0).round(3)
    puts 123.45.round(1 + 1)
    puts 1.2345678912345678.round(15)
    puts 7.5e-22.round(22)
    puts 1.0e-320.round(320)
  RUBY
  expected, errors, ruby = Open3.capture3('ruby', '--disable-gems', source)
  raise errors unless ruby.success?
  %w[all none].each do |passes|
    output, build = Open3.capture2e(hgb, source, '--passes', passes, '-o', exe)
    raise output unless build.success?
    actual, err, native = Open3.capture3({ 'PATH' => dir }, exe)
    unless native.success? && actual == expected && err == errors
      raise "#{passes}: native #{actual.inspect} #{err.inspect} vs Ruby #{expected.inspect} #{errors.inspect}"
    end
  end

  %w[wasi wasm cdylib].each do |target|
    output, status = Open3.capture2e(hgb, source, '--target', target, '-o', exe)
    raise output unless status.exitstatus == 1 && output.include?("target #{target} does not support Process.clock_gettime")
  end

  [
    'p [1.5].sort_by { 0 }', 'p [1].sort_by { "key" }', 'p [1].sort_by { 3.0 }',
    'puts 2.25.round(1, 2)', 'puts 2.25.round("2")', 'puts 2.25.round(half: 1)',
    'puts Process.clock_gettime(Process::CLOCK_REALTIME)', 'puts Process.clock_gettime(1)',
    '$stderr = 1', '$stderr.print "unsupported"'
  ].each do |bad|
    File.write(source, bad)
    output, status = Open3.capture2e(hgb, '--check', source)
    raise "expected rejection for #{bad}: #{output}" unless status.exitstatus == 1 && output.include?("#{source}:")
  end
end
