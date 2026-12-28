# frozen_string_literal: true

require 'open3'
require 'tmpdir'
require 'pathname'

HGB = ARGV.fetch(0)

def project(path, *args, exit_code: 0)
  out, err, status = Open3.capture3(HGB, 'run', path, *args)
  raise "#{path}: exit #{status.exitstatus}\n#{out}#{err}" unless status.exitstatus == exit_code
  return err unless exit_code.zero?
  raise err unless err.empty?
  out
end

def compare(path, *args)
  out = project(path, '--diff', '--', *args)
  raise out unless out.include?('native output matches CRuby')
  puts out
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
  puts 'Native project checks passed'
end
