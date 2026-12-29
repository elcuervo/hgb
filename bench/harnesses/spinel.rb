# frozen_string_literal: true

# Only run trusted benchmarks. Both compilers get the original file.
require 'json'
require 'open3'
require 'rbconfig'

def run(label, *command, **options)
  out, err, status = Open3.capture3(*command, binmode: true, **options)
  unless status.success?
    detail = (err.empty? ? out : err).byteslice(0, 1024).dump
    raise "#{label} failed (#{status}): #{detail}"
  end
  { stdout: out, stderr: err }
end

def source_path(name, root)
  case name
  when 'arrays', 'loop', 'puts' then File.expand_path("../programs/#{name}.rb", __dir__)
  when /\Abm_[a-zA-Z0-9_-]+\z/ then File.join(root, 'benchmark', "#{name}.rb")
  else raise 'expected a Spinel bm_* name, arrays, loop or puts (without .rb)'
  end
end

# Some programs report their own elapsed time. Only allow complete timing
# records, with identical sizes and order. Do not strip arbitrary numbers or
# diagnostics, and never classify this comparison as byte-for-byte parity.
def timing_series(stderr)
  return if stderr.empty?

  stderr.lines.map do |line|
    match = /\An=(\d+)\t(\d+(?:\.\d+)?(?:[eE][+-]?\d+)?) ms\n\z/.match(line)
    return unless match && Float(match[2]).finite?

    match[1]
  end
end

def variable_timing?(source, expected, output)
  return false unless File.basename(source) == 'bm_sort_by.rb'

  sizes = expected[:stdout].scan(/^n=(\d+) checksum=\d+$/).flatten
  !sizes.empty? && timing_series(expected[:stderr]) == sizes && timing_series(output) == sizes
end

def preflight(compilers, source, dir)
  ruby = [RbConfig.ruby, '--disable-gems', source]
  expected = run('CRuby', *ruby, chdir: dir)
  timings = {}
  errors = compilers.filter_map do |name, compiler|
    run("#{name} compile", compiler, source, '-o', File.join(dir, name))
    actual = run(name, "./#{name}", chdir: dir)
    differences = expected.filter_map do |stream, reference|
      output = actual.fetch(stream)
      next if output == reference
      if stream == :stderr && variable_timing?(source, expected, output)
        if timings.empty?
          repeat = run('CRuby', *ruby, chdir: dir)
          unless repeat[:stdout] == expected[:stdout] && repeat[:stderr] != reference && variable_timing?(source, expected, repeat[:stderr])
            raise 'stderr mismatch not explained by variable CRuby timing reports'
          end
          timings[:ruby] = reference
          timings[:repeat] = repeat[:stderr]
        end
        timings[name] = output
        next
      end

      offset = 0
      offset += 1 while reference.getbyte(offset) == output.getbyte(offset)
      "#{stream} mismatch at byte #{offset}: got #{output.byteslice(offset, 32).dump}, CRuby #{reference.byteslice(offset, 32).dump}"
    end
    "#{name}: #{differences.join('; ')}" unless differences.empty?
  rescue RuntimeError, SystemCallError => e
    e.message
  end
  raise errors.join('; ') unless errors.empty?
  timings.empty? ? {} : { timing_stderr: timings }
end

SAMPLES = 15

def median_rss(row)
  samples = row.fetch('measurements')
  raise "expected #{SAMPLES} measurements" unless samples.size == SAMPLES

  peaks = samples.map do |sample|
    raise 'nonzero measurement exit code' unless sample.fetch('exit_code') == 0

    rss = sample.fetch('memory_peak_resident')
    bytes = rss.fetch('value')
    unless rss.fetch('unit') == 'byte' && bytes.is_a?(Numeric) && bytes.positive? && bytes == bytes.to_i
      raise 'expected peak resident memory in whole bytes'
    end
    bytes.to_i
  end
  peaks.sort![SAMPLES / 2]
end

def native_pair(dir)
  rows = JSON.parse(File.read(File.join(dir, 'hyperfine.json'))).fetch('results')
  raise 'expected two native commands' unless rows.size == 2

  commands = rows.to_h { |row| [row.fetch('command'), row] }
  hgb, spinel = commands.fetch_values('./hgb', './spinel')
  # Hyperfine 1.x has wall seconds but no peak resident memory.
  if rows.all? { |row| row.key?('median') }
    return { hgb_ms: hgb.fetch('median') * 1000, spinel_ms: spinel.fetch('median') * 1000 }
  end

  hgb_ms, spinel_ms = [hgb, spinel].map do |row|
    wall = row.fetch('summary').fetch('time_wall_clock')
    raise 'expected wall time in seconds' unless wall.fetch('unit') == 'second' && wall.fetch('count') == SAMPLES

    wall.fetch('median') * 1000
  end
  { hgb_ms:, spinel_ms:, hgb_bytes: File.size(File.join(dir, 'hgb')), spinel_bytes: File.size(File.join(dir, 'spinel')),
    hgb_rss_bytes: median_rss(hgb), spinel_rss_bytes: median_rss(spinel) }
end

def export_native(output, results)
  # Case names accepted by source_path contain no CSV delimiters.
  csv = +"program,hgb_ms,spinel_ms,hgb_bytes,spinel_bytes,hgb_rss_bytes,spinel_rss_bytes\n"
  results.each do |row|
    csv << format("%s,%.6f,%.6f,%d,%d,%d,%d\n", *row.fetch_values(
      :name, :hgb_ms, :spinel_ms, :hgb_bytes, :spinel_bytes, :hgb_rss_bytes, :spinel_rss_bytes
    ))
  end
  File.write(File.join(output, 'native.csv'), csv)
end

return unless $PROGRAM_NAME == __FILE__

if ARGV.first == '--export'
  abort "usage: ruby --disable-gems #{$PROGRAM_NAME} --export OUTPUT_DIR" unless ARGV.size == 2
  output = ARGV.last
  summary = JSON.parse(File.read(File.join(output, 'summary.json'))).fetch('results')
  abort 'expected a nonempty paired benchmark summary' if summary.empty?
  results = summary.map do |record|
    name = record.fetch('name')
    source_path(name, output) # Validate saved names before using them as paths.
    abort "#{name}: #{record['error']}" if record.key?('error')
    pair = native_pair(File.join(output, name))
    abort "#{name}: peak resident memory requires Hyperfine 2" unless pair.key?(:hgb_rss_bytes)
    unless record.fetch_values('hgb_ms', 'spinel_ms') == pair.fetch_values(:hgb_ms, :spinel_ms)
      abort "#{name}: wall times do not match summary.json"
    end
    { name:, **pair }
  end
  export_native(output, results)
  exit
end

hgb, root, output, *names = ARGV
abort "usage: ruby --disable-gems #{$PROGRAM_NAME} HGB SPINEL_ROOT NEW_OUTPUT_DIR (--coverage | CASE ...)" if names.empty?
abort 'run with CRuby 4' unless RUBY_ENGINE == 'ruby' && RUBY_VERSION.start_with?('4.')
root = File.expand_path(root)
compilers = { 'hgb' => File.expand_path(hgb), 'spinel' => File.join(root, 'bin', 'spinel') }
begin
  Dir.mkdir(output)
rescue SystemCallError => e
  abort "cannot create new output directory: #{e.message}"
end

# Coverage always uses every release file. Do not require Spinel itself to
# compile them, or silently exclude a case that fails the CRuby oracle.
if names == ['--coverage']
  sources = Dir[File.join(root, 'benchmark', 'bm_*.rb')]
  abort 'no benchmark/bm_*.rb files found' if sources.empty?
  native = compilers.slice('hgb')
  results = sources.map do |source|
    name = File.basename(source, '.rb')
    stage = 'check'
    run('check', native['hgb'], '--check', source)
    stage = 'native'
    dir = File.join(output, name)
    Dir.mkdir(dir)
    comparison = preflight(native, source, dir)
    stage = comparison.empty? ? 'match' : 'timing'
    puts "#{stage}  #{name}"
    { name:, stage:, **comparison }
  rescue RuntimeError, SystemCallError => e
    warn "#{stage} #{name}: #{e.message}"
    { name:, stage:, error: e.message }
  end
  counts = results.map { |r| r[:stage] }.tally
  total = results.size
  matches = counts.fetch('match', 0)
  timed = counts.fetch('timing', 0)
  puts "#{total - counts.fetch('check', 0)}/#{total} checked, #{matches}/#{total} byte-exact, #{timed} timing-only, #{matches + timed}/#{total} compatible"
  File.write(File.join(output, 'summary.json'), JSON.pretty_generate(ruby: RUBY_DESCRIPTION, results:))
  exit(matches + timed == total && timed <= 1)
end

printf "%-24s %12s %12s\n", 'Native median (ms)', 'hgb', 'Spinel'
results = names.map do |name|
  source = source_path(name, root)
  dir = File.join(output, name)
  Dir.mkdir(dir)
  comparison = preflight(compilers, source, dir)
  run('hyperfine', 'hyperfine', '-N', '--warmup', '3', '--runs', SAMPLES.to_s,
      '--export-json', 'hyperfine.json', './hgb', './spinel', chdir: dir)
  pair = native_pair(dir)
  printf "%-24s %12.3f %12.3f\n", name, pair[:hgb_ms], pair[:spinel_ms]
  { name:, **pair, **comparison }
rescue RuntimeError, SystemCallError, JSON::ParserError, KeyError => e
  warn "#{name}: #{e.message}"
  { name:, error: e.message }
end
File.write(File.join(output, 'summary.json'), JSON.pretty_generate(ruby: RUBY_DESCRIPTION, results:))
exit 1 if results.any? { |result| result.key?(:error) }
if results.all? { |result| result.key?(:hgb_rss_bytes) }
  export_native(output, results)
else
  warn 'No native.csv: peak resident memory requires Hyperfine 2 for every case'
end
