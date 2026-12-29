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
  when 'arrays', 'loop', 'puts' then File.join(__dir__, "#{name}.rb")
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

def measure(dir)
  run('hyperfine', 'hyperfine', '-N', '--warmup', '3', '--runs', '15',
      '--export-json', 'hyperfine.json', './hgb', './spinel', chdir: dir)
  results = JSON.parse(File.read(File.join(dir, 'hyperfine.json'))).fetch('results')
  results.to_h do |row|
    # Hyperfine 2 groups its statistics by metric; 1.x reports seconds directly.
    seconds = row.fetch('median') { row.fetch('summary').fetch('time_wall_clock').fetch('median') }
    [row.fetch('command'), seconds * 1000]
  end
end

return unless $PROGRAM_NAME == __FILE__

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
  times = measure(dir)
  hgb_ms = times.fetch('./hgb')
  spinel_ms = times.fetch('./spinel')
  printf "%-24s %12.3f %12.3f\n", name, hgb_ms, spinel_ms
  { name:, hgb_ms:, spinel_ms:, **comparison }
rescue RuntimeError, SystemCallError, JSON::ParserError, KeyError => e
  warn "#{name}: #{e.message}"
  { name:, error: e.message }
end
File.write(File.join(output, 'summary.json'), JSON.pretty_generate(ruby: RUBY_DESCRIPTION, results:))
exit 1 if results.any? { |result| result.key?(:error) }
