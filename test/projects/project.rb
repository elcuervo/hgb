# frozen_string_literal: true

require 'open3'
require 'tmpdir'
require 'pathname'

HGB = ARGV.fetch(0)

def project(path, *args, exit_code: 0, harness: nil)
  out, err, status = Open3.capture3({ 'HGB_HARNESS' => harness }, HGB, 'run', path, *args)
  raise "#{path}: exit #{status.exitstatus}\n#{out}#{err}" unless status.exitstatus == exit_code
  return err unless exit_code.zero?
  raise err unless err.empty?
  out
end

def compare(path, *args, harness: nil)
  out = project(path, '--diff', '--', *args, harness:)
  raise out unless out.include?('native output matches CRuby')
  puts out
end

def proof_projects(dir, entry, helper)
  File.write(File.join(dir, 'lib', 'unused.rb'), "def unused\n  unknown_backend.fetch(:value)\nend\n")
  source = <<~'RUBY'
    require_relative 'unused'
    class Rate
      #: (Integer) -> Integer
      def self.apply(n)
        if 2 * 3 < 7
          n * 7
        else
          0
        end
      end
    end
    module Label
      def total(n)
        Rate.apply(n)
      end
    end
  RUBY
  File.write(helper, source)
  File.write(entry, <<~'RUBY')
    require_relative 'lib/label'
    require_relative 'lib/unused'
    include Label
    if ARGV.size > 0
      puts total(3)
    end
    raise 'must never execute'
  RUBY
  report = project(dir, '--proof')
  raise report unless report.include?('Files: 3') && report.include?('Linked methods: 2') &&
                      report.include?('lib/unused.rb') && !report.include?('def unused') &&
                      !report.include?('hgb_link_') && !report.include?('must never execute')
  raise report unless report.match?(/def Rate\.apply .*label\.rb:4\n .*label\.rb:5 .*6 < 7 is truthy/) &&
                      report.match?(/def Label#total .*label\.rb:13 .*no conditional sites/) &&
                      report.match?(/main\.rb:4 .*unknown test/) && report.include?('1 of 4 outcomes excluded')
  raise report unless report.include?('if 2 * 3 < 7') && report.include?('if ARGV.size > 0') &&
                      report.include?('^') && !report.include?("\e")
  focused = project(entry, '--proof', '--excluded')
  raise focused unless focused.include?('1 of 4 outcomes excluded') && focused.include?('6 < 7 is truthy') &&
                       focused.include?('falsy excluded') && !focused.include?('unknown test') &&
                       !focused.include?('truthy possible') && !focused.include?('def Label#total')
  raise focused unless focused.include?('if 2 * 3 < 7') && !focused.include?('ARGV.size')

  # The linked dependency has two sites, including a test that is never reached.
  File.write(helper, source.sub('0', 'ARGV[0] ? 1 : 0'))
  summary = project(dir, '--proof', '--summary')
  raise summary unless summary.include?('Project: 3 of 6 outcomes excluded  /  2 of 3 sites affected') &&
                       summary.include?('main.rb: 0 of 2 outcomes excluded') &&
                       summary.include?('lib/label.rb: 3 of 4 outcomes excluded  /  2 of 2 sites affected') &&
                       summary.include?('lib/unused.rb: 0 of 0 outcomes excluded') &&
                       summary.include?('Type check passed') && !summary.include?('def Rate.apply') &&
                       !summary.include?('ARGV') && !summary.include?('must never execute')

  # The impossible result still violates the signature in the dependency.
  File.write(helper, source.sub('0', "'free'"))
  %w[--excluded --summary].each do |view|
    out, err, status = Open3.capture3({ 'HGB_HARNESS' => nil }, HGB, 'run', dir, '--proof', view)
    raise out + err unless status.exitstatus == 1 && out.include?('1 of 4 outcomes excluded') &&
                           out.include?('Type check failed') && out.include?('label.rb:8:') &&
                           err.include?('label.rb:8:') && err.include?('incompatible types')
    raise out if view == '--excluded' && !(out.include?('falsy excluded') && out.include?("'free'"))
  end

  # A linked name can be longer or shorter than its Ruby spelling. Both
  # calls before the comparison shift its linked byte column.
  File.write(helper, source)
  File.write(entry, <<~'RUBY')
    require_relative 'lib/label'
    include Label
    if total(1) + total(2) > Rate.apply(3)
      puts 1
    end
    if Rate.
         apply(1) > 0
      puts 2
    end
  RUBY
  report = project(entry, '--proof')
  lines = report.lines
  row = lines.index { |line| line.include?('if total(1) + total(2) > Rate.apply(3)') }
  raise report unless row && lines[row + 1].index('^') == lines[row].rindex('>') &&
                      report.include?('main.rb:7') && report.include?('apply(1) > 0') && !report.include?('hgb_link_')

  File.write(entry, "puts ARGV[0] ? 1 : 2\n")
  focused = project(dir, '--proof', '--excluded')
  raise focused unless focused.include?('0 of 2 outcomes excluded') && focused.include?('No excluded outcomes')
  File.write(entry, "puts 7\n")
  empty = project(entry, '--proof')
  raise empty unless empty.include?('No conditional sites') && empty.include?('Type check passed')
  summary = project(entry, '--proof', '--summary')
  raise summary unless summary.include?('Project: 0 of 0 outcomes excluded') && summary.include?('main.rb: 0 of 0')
  [%w[--excluded], %w[--summary], %w[--proof --], %w[--proof --excluded --excluded], %w[--proof --diff],
   %w[--proof --summary --summary], %w[--proof --summary --excluded], %w[--proof --excluded --summary],
   %w[--proof --summary -- foo], %w[--proof --runtime blood]].each do |args|
    raise unless project(entry, *args, exit_code: 2).include?('--proof [--excluded|--summary]')
  end
  raise unless project('--proof', exit_code: 2).include?('usage:')
  raise unless project('--proof', '--runtime', 'blood', exit_code: 2).include?('usage:')
  File.write(entry, "puts 3 / 0\n")
  raise unless project(dir, '--proof', exit_code: 1).include?('main.rb:1:')
  File.write(entry, "require_relative ARGV[0]\n")
  raise unless project(dir, '--proof', exit_code: 1).include?('literal require_relative')
end

def harness_projects(dir, entry)
  loader = File.join(dir, 'loader.rb')
  File.write(loader, <<~'RUBY')
    if RUBY_ENGINE == "spinel"
      require_relative "missing"
    else
      unless defined?(run_benchmark)
        require ENV.fetch("UNKNOWN_LOADER")
      end
    end
  RUBY
  File.write(entry, <<~'RUBY')
    require_relative 'loader'
    COUNT = 1_2
    EXPECTED = COUNT * 2 + 4

    def twice(n)
      n * 2
    end

    @result = 0
    2.times do
      @result = @result + twice(1)
    end

    run_benchmark(7) do
      a = Array.new(COUNT, 0)
      COUNT.times do |i|
        2.times { a[i] += 1 }
      end
      if a[1] != 2
        raise "incorrect result"
      end
      @result = twice(COUNT) + @result
      puts @result
    end

    raise "unexpected result: #{@result}" unless @result == EXPECTED
  RUBY
  raise unless project(entry, '--check', exit_code: 1).include?('loader.rb:1:')
  compare(entry, harness: 'once')
  raise unless project(entry, '--check', harness: 'other', exit_code: 1).include?('HGB_HARNESS')

  File.write(entry, "run_benchmark(1) do\n  if 1 != 2\n    raise \"wrong answer\"\n  end\nend\n")
  diagnostic = project(entry, '--diff', harness: 'once', exit_code: 1)
  raise diagnostic unless diagnostic.include?('CRuby exit 1, native ') && !diagnostic.include?('native exit 0')

  File.write(entry, "require_relative 'loader'\nrun_benchmark(1) do\n  puts ARGV[true]\nend\n")
  diagnostic = project(entry, '--check', harness: 'once', exit_code: 1)
  raise diagnostic unless diagnostic.include?('main.rb:3:') && diagnostic.include?('incompatible types')

  # Even an opted-in loader cannot run arbitrary setup in the selected arm.
  marker = File.join(dir, 'unsafe')
  File.write(loader, "if RUBY_ENGINE == 'ruby'\n  File.write(#{marker.dump}, 'bad')\nend\n")
  diagnostic = project(entry, '--check', harness: 'once', exit_code: 1)
  raise diagnostic unless diagnostic.include?('loader.rb:2:') && !File.exist?(marker)

  {
    'run_benchmark(puts(1)) { puts 2 }' => 'run_benchmark(integer)',
    'run_benchmark(3) { |i| puts i }' => 'parameterless block',
    'puts run_benchmark(1) { puts 2 }' => 'top-level run_benchmark',
    "def run_benchmark(n)\n  n\nend\nrun_benchmark(1) { puts 2 }" => 'cannot redefine',
    'run_benchmark(3) { @n = 0 }' => 'initialize instance variable',
    "hgb_ivar_n = 1\nrun_benchmark(3) { puts hgb_ivar_n }" => 'reserved harness local'
  }.each do |source, message|
    File.write(entry, "#{source}\n")
    diagnostic = project(entry, '--check', harness: 'once', exit_code: 1)
    raise diagnostic unless diagnostic.include?('main.rb:1:') && diagnostic.include?(message)
  end
end

def rails_projects(dir, chatwoot, fizzy)
  { 'chatwoot' => [chatwoot, 'integrations', 'cache_keys_helper', 'get_prefixed_cache_key(42, name)'],
    'fizzy' => [fizzy, 'search', 'pagination_helper', 'pagination_frame_id_for(name, 7)'] }.each do |app, (root, model, helper, call)|
    base = Pathname.new(root).realpath.join('app').relative_path_from(Pathname.new(dir).realpath)
    path = File.join(dir, "#{app}.rb")
    File.write(path, <<~RUBY)
      require_relative '#{base}/models/#{model}'
      require_relative '#{base}/helpers/#{helper}'
      include #{helper.split('_').map(&:capitalize).join}
      puts #{model.capitalize}.table_name_prefix
      i = 0
      while i < ARGV.size
        name = ARGV[i]
        puts #{call}
        i += 1
      end
    RUBY
    compare(path, 'inbox', '', 'café $x', 'a-b')
    puts project(path, '--', 'inbox')
  end
end

Dir.mktmpdir('hgb-project') do |dir|
  if ARGV.length == 2
    # ruby/ruby-bench ad736c2140ac3baa10b7fab4ed18f760f27a47d9, untouched.
    %w[loops-times fib send_rubyfunc_inline].each do |name|
      compare(File.join(ARGV[1], 'benchmarks', "#{name}.rb"), harness: 'once')
    end
    next
  end
  if ARGV.length == 3
    rails_projects(dir, ARGV[1], ARGV[2])
    next
  end
  Dir.mkdir(File.join(dir, 'lib'))
  entry = File.join(dir, 'main.rb')
  helper = File.join(dir, 'lib', 'label.rb')
  File.write(File.join(dir, 'lib', 'count.rb'), <<~'RUBY')
    class Count
      def self.items
        ARGV.length
      end
    end
  RUBY
  File.write(helper, <<~'RUBY')
    require_relative 'count'
    module Label
      def format_item(value, n)
        good = n >= 0
        "€#{value}#{n} $raw #{good}"
      end
      def unused
        unknown_backend.fetch(:value)
      end
    end
  RUBY
  File.write(entry, <<~'RUBY')
    require_relative 'lib/label'
    require_relative 'lib/count.rb'
    include Label
    values = [1, 2]
    puts Count.items
    i = 0
    while i < ARGV.size
      puts format_item(ARGV[i], values[i])
      i += 1
    end
    puts ARGV[-1]
    puts '#{literal}'
  RUBY
  compare(dir, 'é', "tail\n")
  exe = File.join(dir, 'native')
  project(entry, '-o', exe)
  File.rename(helper, "#{helper}.saved")
  output, status = Open3.capture2({ 'PATH' => '' }, exe, 'hello', '--flag', binmode: true)
  raise output unless status.success? && output == "2\n€hello1 $raw true\n€--flag2 $raw true\n--flag\n\#{literal}\n".b
  raise unless project(dir, '--check', exit_code: 1).include?('main.rb:1:')
  File.write(helper, <<~'RUBY')
    module Label
      #: (String, Integer) -> Integer
      def format_item(value, n)
        "#{value} #{n}"
      end
    end
  RUBY
  diagnostic = project(entry, '--check', exit_code: 1)
  raise diagnostic unless diagnostic.include?('label.rb:4:') && diagnostic.include?('incompatible types')
  File.write(entry, "require_relative ARGV[0]\n")
  raise unless project(dir, '--check', exit_code: 1).include?('literal require_relative')
  File.write(entry, "require_relative 'lib/label'\n")
  File.write(helper, "puts 'must not be ignored'\n")
  raise unless project(dir, '--check', exit_code: 1).include?('label.rb:1:')
  File.write(entry, "a = [1]\nputs \"\#{a}\"\n")
  raise unless project(dir, '--check', exit_code: 1).include?('array interpolation')
  File.write(entry, "puts ARGV[true]\n")
  raise unless project(dir, '--check', exit_code: 1).include?('incompatible types')
  File.write(entry, "puts ARGV.size\n")
  raise unless project(dir) == "0\n"
  project(dir, '--check')
  project(dir, '-o', exit_code: 2)
  proof_projects(dir, entry, helper)
  harness_projects(dir, entry)
  puts 'Native project checks passed'
end
