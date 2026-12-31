# frozen_string_literal: true

# Trusted fixtures only. A native service inside CRuby is not a Blood-only boot.
require 'fileutils'
require_relative 'spinel'

abort "usage: ruby --disable-gems #{$PROGRAM_NAME} HGB NEW_OUTPUT_DIR" unless ARGV.size == 2
abort 'run with CRuby 4' unless RUBY_ENGINE == 'ruby' && RUBY_VERSION.start_with?('4.')
WARMUPS = Integer(ENV.fetch('HGB_PROJECT_WARMUPS', '3'))
RUNS = Integer(ENV.fetch('HGB_PROJECT_RUNS', SAMPLES.to_s))
abort 'expected nonnegative warmups and positive runs' unless WARMUPS >= 0 && RUNS.positive?

def execute(dir, command, timed: false, workers: nil)
  env = { 'HGB_REQUEST_NS' => timed ? '1' : nil, 'HGB_NATIVE_STATS' => workers ? '1' : nil }
  exe, *args = command
  start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
  out, err, status = Open3.capture3(env, [exe, exe], *args, chdir: dir, binmode: true)
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) - start
  result = { exit: status.exitstatus, signal: status.termsig, stdout: out, stderr: err }
  return [result, nil] unless status.success?

  sample = { launch_ns: elapsed }
  if workers
    counts = Hash.new(0)
    err.gsub!(/^HGB_NATIVE_CALLS=(\d+) (\d+)\n/) do
      counts[Regexp.last_match(1).to_i] += Regexp.last_match(2).to_i
      ''
    end
    sample[:native_versions] = counts
    sample[:native_calls] = workers.transform_values { |worker| counts[worker[:version]] }
    return [result, nil] unless sample[:native_calls] == workers.transform_values { |worker| worker[:calls] }
  end
  if timed
    record = err.match(/^HGB_REQUEST_NS=([1-9]\d{0,18}) (100)\n/)
    return [result, nil] unless record && err.each_line.one? { |line| line.start_with?('HGB_REQUEST_NS=') }

    err.slice!(record.begin(0)...record.end(0))
    sample[:batch_ns] = record[1].to_i
    sample[:requests] = record[2].to_i
  end
  [result, sample]
end

def median(values)
  sorted = values.sort
  (sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2]).fdiv(2)
end

# Profile the unmodified entry. Require native coverage of every observed call
# to the route and both helpers, not just successful compilation of a binary.
def build_profile(dir, blood, output, name)
  path = File.join(output, "#{name}.json")
  exe = File.join(output, "#{name}-profiled")
  training, = execute(dir, [*blood, '--profile-out', path])
  report = { training: }
  return report unless training[:exit] == 0

  data = JSON.parse(File.read(path))
  route = name == :hanami ? ['handle', 'hanami/app/actions/deposits/show.rb'] : ['<block>', "#{name}_app.rb"]
  targets = { route:, quote: ['quote', 'quote.rb'], maturity: ['maturity', 'deposit.rb'] }
  if name == :sinatra
    targets[:params] = ['[]', '/sinatra/indifferent_hash.rb']
    targets[:key] = ['convert_key', '/sinatra/indifferent_hash.rb']
  elsif name == :hanami
    targets[:params] = ['[]', '/hanami/action/params.rb']
  end
  definitions = data.fetch('definitions')
  report[:workers] = targets.to_h do |label, (method, file)|
    index = definitions.index do |d|
      d['name'] == method && (file.start_with?('/') ? d['file'].end_with?(file) : d['file'] == File.join(output, 'projects', file))
    end
    return report unless index

    calls = data.fetch('observations').sum { |row| row['definition'] == index ? row['calls'] : 0 }
    return report unless calls.positive?

    [label, { version: definitions[index]['version'], file: definitions[index]['file'], method:, calls: }]
  end
  report[:build], = execute(dir, [*blood, '--profile-in', path, '-o', exe])
  report[:command] = [exe] if report[:build][:exit] == 0
  report
end

def compare(dir, commands, web: false, profile: nil)
  expected, = execute(dir, commands.fetch(:cruby))
  return { status: 'reference_failed', expected: } unless expected[:exit] == 0

  modes = {}
  commands.except(:cruby).each do |name, command|
    workers = name == :profiled ? profile[:workers] : nil
    actual, sample = execute(dir, command, workers:)
    modes[name] = if actual != expected
                    { status: actual[:exit] == 0 ? 'mismatch' : 'runtime_failed', actual: }
                  elsif !sample
                    { status: 'native_miss', actual: }
                  else
                    { status: 'match' }
                  end
  end
  matching = modes.select { |_, row| row[:status] == 'match' }.keys
  result = { expected:, modes: }
  return result if matching.empty?

  engines = [:cruby, *matching]
  samples = engines.to_h { |name| [name, []] }
  (WARMUPS + RUNS).times do |round|
    engines.rotate(round).each do |name|
      workers = name == :profiled ? profile[:workers] : nil
      actual, sample = execute(dir, commands.fetch(name), timed: web, workers:)
      return result.merge(status: 'invalid_timing', name:, round:, actual:) if actual[:exit] == 0 && !sample
      return result.merge(status: 'unstable', name:, round:, actual:) unless actual == expected
      samples[name] << sample if round >= WARMUPS
    end
  end
  timings = samples.transform_values do |rows|
    stats = { samples: rows, launch_ms: median(rows.map { |r| r[:launch_ns] }) / 1e6 }
    if web
      stats[:request_us] = median(rows.map { |r| r[:batch_ns].fdiv(r[:requests]) }) / 1000
      stats[:requests_per_second] = median(rows.map { |r| r[:requests] * 1e9 / r[:batch_ns] })
    end
    stats
  end
  result.merge(timings:)
end

hgb, output = ARGV.map { |path| File.expand_path(path) }
Dir.mkdir(output, 0o700)
# Hanami and Rails may create logs and tmp files during boot.
projects = File.join(output, 'projects')
FileUtils.cp_r(File.expand_path('../projects', __dir__), projects)
ENV.update('BUNDLE_GEMFILE' => File.join(projects, 'Gemfile'), 'BUNDLE_FROZEN' => 'true',
           'BUNDLE_PATH__SYSTEM' => 'true', 'RAILS_ENV' => 'test', 'RACK_ENV' => 'test', 'HANAMI_ENV' => 'test')
%w[APP_ENV RUBYOPT RUBYLIB RUBY_YJIT_ENABLE RUBY_ZJIT_ENABLE].each { |key| ENV.delete(key) }
apps = File.expand_path('../../examples/apps', __dir__)
savings = File.join(apps, 'savings.rb')
shipping = File.join(apps, 'shipping/batch.rb')
binary = File.join(output, 'savings')
library = File.join(output, RUBY_PLATFORM.include?('darwin') ? 'deposit.dylib' : 'deposit.so')
builds = {
  aot: [hgb, savings, '-o', binary],
  hybrid: [hgb, File.join(projects, 'deposit.rb'), '--target', 'cdylib', '-o', library]
}.transform_values { |command| execute(output, command).first }
version = run('hgb version', hgb, '--version')[:stdout].strip
puts "#{RUBY_DESCRIPTION}; #{version}; #{WARMUPS} warmups, #{RUNS} runs"
printf "%-12s %-8s %-16s %10s %10s %9s %10s %10s\n", 'Project', 'Mode', 'Compatibility', 'Ruby ms', 'hgb ms', 'Ruby/hgb', 'Ruby RPS', 'hgb RPS'
failed = false
cases = { savings: savings, shipping: shipping, rack: 'rack_app.rb', hanami: 'hanami/main.rb',
          sinatra: 'sinatra_app.rb', rails: 'rails_app.rb' }
results = cases.to_h do |name, entry|
  source = File.expand_path(entry, projects)
  web = !%i[savings shipping].include?(name)
  dir = web ? File.dirname(source) : output
  args = name == :savings ? %w[25000 425 30] : []
  ruby = web ? [RbConfig.ruby, source] : [RbConfig.ruby, '--disable-gems', source, *args]
  blood = [hgb, 'run', source, '--runtime', 'blood']
  blood.push('--', *args) unless args.empty?
  commands = { cruby: ruby, blood: blood }
  mode = web ? :hybrid : :aot
  if name != :shipping && builds[mode][:exit] == 0
    commands[mode] = web ? [*ruby, library] : [binary, *args]
  end
  profile = nil
  if %i[rack sinatra hanami].include?(name)
    profile = builds[:"#{name}_profiled"] = build_profile(dir, blood, output, name)
    commands[:profiled] = profile[:command] if profile[:command]
  end
  result = compare(dir, commands, web:, profile:)
  if profile && !result[:status]
    unless profile[:training] == result[:expected] && commands[:profiled]
      result[:modes][:profiled] = { status: 'profile_failed', actual: profile[:build] || profile[:training] }
    end
  end
  result.merge!(commands:, dir:)
  if result[:status]
    failed = true
    warn "#{name}: #{result[:status]}: #{(result[:actual] || result[:expected])[:stderr]}"
  else
    if name != :shipping && !commands.key?(mode)
      result[:modes][mode] = { status: 'compile_failed', actual: builds[mode] }
    end
    result[:modes].each do |engine, row|
      status = row[:status]
      if status == 'match'
        ref, candidate = result[:timings].fetch_values(:cruby, engine)
        ratio = ref[:launch_ms] / candidate[:launch_ms]
        row[:launch_ratio] = ratio
        printf "%-12s %-8s %-16s %10.3f %10.3f %8.2fx %10s %10s\n", name, engine, status,
               ref[:launch_ms], candidate[:launch_ms], ratio, *[ref, candidate].map { |t| t[:requests_per_second]&.round(2) || '-' }
      else
        actual = row[:actual]
        failed = true unless engine == :blood && !%i[shipping rack hanami sinatra].include?(name) && actual[:exit] == 1
        lines = actual[:stderr].lines
        diagnostic = lines.find { |line| line.match?(/:\d+:\d+:/) } || lines.first
        printf "%-12s %-8s %-16s %s\n", name, engine, status, diagnostic&.strip
      end
    end
  end
  [name, result]
end
puts "Whole-app Blood matches: #{results.count { |_, r| r.dig(:modes, :blood, :status) == 'match' && !r[:status] }}/#{results.size}"
report = { ruby: RUBY_DESCRIPTION, hgb:, version:, warmups: WARMUPS, runs: RUNS, builds:, results: }
File.write(File.join(output, 'summary.json'), JSON.pretty_generate(report))
exit 1 if failed
