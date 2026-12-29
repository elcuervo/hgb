# frozen_string_literal: true

require 'optparse'
require_relative 'spinel'

def prepare(name, compilers, output, sizes, seed, include_ruby)
  source = File.expand_path("../programs/#{name}.rb", __dir__)
  dir = File.join(output, name)
  Dir.mkdir(dir)
  binaries = compilers.to_h do |engine, compiler|
    binary = File.join(dir, engine)
    run("compile #{name} with #{engine}", compiler, source, '-o', binary)
    [engine, [binary]]
  end
  inputs = sizes.to_h do |size|
    args = [size.to_s, seed.to_s]
    expected = run('CRuby', RbConfig.ruby, '--disable-gems', source, *args)
    binaries.each do |engine, command|
      label = "#{name} #{engine} #{args.join(' ')}"
      actual = run(label, *command, *args)
      abort "#{label}: got #{actual.inspect}, expected #{expected.inspect} from CRuby" unless actual == expected
    end
    [size, { args:, expected: }]
  end
  binaries['ruby'] = [RbConfig.ruby, '--disable-gems', source] if include_ruby
  { name:, source:, binaries:, inputs: }
end

def launch(command, args)
  start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
  pid = Process.spawn(*command, *args, out: File::NULL, err: File::NULL)
  _, status = Process.wait2(pid)
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) - start
  abort "#{command.join(' ')} #{args.join(' ')}: #{status}" unless status.success?
  elapsed
end

# Mirror the entire launch sequence on every second round, then rotate sizes.
def measure(round, binaries, inputs)
  order = inputs.keys.rotate(round / 2).each_with_index.flat_map do |size, index|
    engines = binaries.keys.rotate(round / 2)
    engines.reverse! if index.odd?
    engines.map { |engine| [size, engine] }
  end
  order.reverse! if round.odd?
  order.map do |size, engine|
    wall_ns = launch(binaries.fetch(engine), inputs.fetch(size).fetch(:args))
    { size:, engine:, wall_ns: }
  end
end

# Least squares with a free intercept: fixed launch time cancels in the slope.
def slope(rows)
  n = rows.size
  x = rows.sum { |r| r[:size] }
  y = rows.sum { |r| r[:wall_ns] }
  xy = rows.sum { |r| r[:size] * r[:wall_ns] }
  xx = rows.sum { |r| r[:size]**2 }
  (n * xy - x * y).fdiv(n * xx - x**2)
end

def median(sorted)
  (sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2]).fdiv(2)
end

def spread(values)
  sorted = values.sort
  half = sorted.size / 2
  { median: median(sorted), q1: median(sorted.first(half)), q3: median(sorted.last(half)) }
end

def summarize(samples)
  medians = samples.flatten.group_by { |r| r[:size] }.transform_values do |rows|
    rows.group_by { |r| r[:engine] }.transform_values { |runs| median(runs.map { |r| r[:wall_ns] }.sort) }
  end
  slopes = samples.map do |round|
    pair = round.group_by { |r| r[:engine] }.transform_values { |rows| slope(rows) }
    pair['hgb_minus_spinel'] = pair.fetch('hgb') - pair.fetch('spinel')
    pair['hgb_minus_baseline'] = pair.fetch('hgb') - pair.fetch('baseline') if pair.key?('baseline')
    pair
  end
  costs = slopes.first.keys.to_h { |key| [key, spread(slopes.map { |pair| pair.fetch(key) })] }
  { median_wall_ns: medians, slopes_ns_per_iteration: slopes, ns_per_iteration: costs }
end

sizes = [1_000_000, 4_000_000, 12_000_000]
seed = 17
rounds = 12
warmups = 2
include_ruby = false
baseline = nil
options = OptionParser.new do |o|
  o.banner = "usage: ruby --disable-gems #{$PROGRAM_NAME} HGB SPINEL_ROOT NEW_OUTPUT_DIR [options]"
  o.on('--sizes N,N,N', Array, 'Increasing iteration counts') { |list| sizes = list.map { |s| Integer(s, 10) } }
  o.on('--seed N', Integer, 'Initial state') { |n| seed = n }
  o.on('--ruby', 'Also time the CRuby oracle, without gems or JIT') { include_ruby = true }
  o.on('--baseline HGB', 'Also compile and time a previous hgb build') { |path| baseline = File.expand_path(path) }
  o.on('--rounds N', Integer, 'Timed rounds (positive even number)') { |n| rounds = n }
  o.on('--warmups N', Integer, 'Untimed rounds') { |n| warmups = n }
end
begin
  options.parse!
rescue OptionParser::ParseError, ArgumentError => e
  abort "#{e.message}\n#{options}"
end
abort options.to_s unless ARGV.size == 3
abort 'run with CRuby 4' unless RUBY_ENGINE == 'ruby' && RUBY_VERSION.start_with?('4.')
unless sizes.size >= 3 && sizes.each_cons(2).all? { |a, b| a < b } && sizes.first > 0 && sizes.last <= 2_147_483_647
  abort 'use at least three increasing sizes in 1..2147483647'
end
abort 'use a seed in 1..2147483646' unless seed.between?(1, 2_147_483_646)
abort 'use positive even rounds and nonnegative warmups' unless rounds.positive? && rounds.even? && warmups >= 0

hgb, root, output = ARGV.map { |path| File.expand_path(path) }
compilers = { 'hgb' => hgb, 'spinel' => File.join(root, 'bin', 'spinel') }
compilers['baseline'] = baseline if baseline
Dir.mkdir(output, 0o700)
cases = %w[dispatch integer].map { |name| prepare(name, compilers, output, sizes, seed, include_ruby) }
puts "#{RUBY_DESCRIPTION}; #{warmups} warmups, #{rounds} rounds, seed #{seed}"
puts 'Median ns/iteration [Q1, Q3]; negative paired difference favors hgb'
warn 'Smoke only: too few rounds to assess variability' if rounds < 8
cases.each do |work|
  binaries, inputs = work.fetch_values(:binaries, :inputs)
  warmups.times { |i| measure(i, binaries, inputs) }
  samples = Array.new(rounds) { |i| measure(i, binaries, inputs) }
  work.merge!(samples:, **summarize(samples))
  puts work[:name]
  work[:ns_per_iteration].each do |key, stats|
    printf "  %-18s %9.4f [%9.4f, %9.4f]\n", key, *stats.fetch_values(:median, :q1, :q3)
  end
end
report = { ruby: RUBY_DESCRIPTION, compilers:, sizes:, seed:, rounds:, warmups:, results: cases }
File.write(File.join(output, 'summary.json'), JSON.pretty_generate(report))
