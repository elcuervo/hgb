# frozen_string_literal: true

# Trusted examples only. No server, network or Ruby host for the Blood runs.
require 'shellwords'
require_relative 'spinel'

abort "usage: ruby --disable-gems #{$PROGRAM_NAME} HGB NEW_OUTPUT_DIR" unless ARGV.size == 2
abort 'run with CRuby 4' unless RUBY_ENGINE == 'ruby' && RUBY_VERSION.start_with?('4.')
hgb, output = ARGV.map { |path| File.expand_path(path) }
Dir.mkdir(output, 0o700)
apps = File.expand_path('../../examples/apps', __dir__)
File.open(File.join(output, 'requests.txt'), 'w') do |file|
  10_000.times do |i|
    status = i % 41 == 0 ? 503 : 200
    file.puts "#{status} #{(i * 73) % 1201}"
  end
end

cases = {
  'savings' => ['savings.rb', %w[25000 425 30]],
  'latency' => ['latency.rb', ['requests.txt']],
  'shipping' => ['shipping/batch.rb', []]
}
commands = cases.map do |name, (file, args)|
  source = File.join(apps, file)
  ruby = [RbConfig.ruby, '--disable-gems', source, *args]
  candidate = if name == 'shipping'
                [hgb, 'run', source, '--runtime', 'blood']
              else
                run("compile #{name}", hgb, source, '-o', File.join(output, name))
                ["./#{name}", *args]
              end
  expected = run('CRuby', *ruby, chdir: output)
  actual = run(name, *candidate, chdir: output)
  abort "#{name}: output differs from CRuby" unless actual == expected
  [name, [candidate, ruby].map(&:shelljoin)]
end

puts RUBY_DESCRIPTION
printf "%-21s %10s %10s %12s %12s\n", 'Median per launch', 'hgb ms', 'CRuby ms', 'hgb MiB', 'CRuby MiB'
commands.each do |name, pair|
  run('hyperfine', 'hyperfine', '-N', '--warmup', '3', '--runs', SAMPLES.to_s,
      '--export-json', "#{name}.json", *pair, chdir: output)
  rows = JSON.parse(File.read(File.join(output, "#{name}.json"))).fetch('results')
  abort "#{name}: unexpected command order" unless rows.map { |row| row.fetch('command') } == pair
  rss = rows.map { |row| median_rss(row) / 1048576.0 }
  times = rows.map do |row|
    wall = row.fetch('summary').fetch('time_wall_clock')
    raise 'expected wall time in seconds' unless wall.fetch('unit') == 'second' && wall.fetch('count') == SAMPLES

    wall.fetch('median') * 1000
  end
  mode = name == 'shipping' ? 'Blood runtime' : 'AOT'
  printf "%-21s %10.3f %10.3f %12.2f %12.2f\n", "#{name} (#{mode})", *times, *rss
end
