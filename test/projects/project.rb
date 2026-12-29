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
  harness_projects(dir, entry)
  puts 'Native project checks passed'
end
