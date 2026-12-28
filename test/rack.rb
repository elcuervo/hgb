# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'
require 'rbconfig'

Dir.mktmpdir('hgb-rack') do |root|
  entry = "#{root}/entry.rb"
  cmd = [File.expand_path(ARGV.fetch(0)), 'run', entry, '--runtime', 'blood']
  env = { 'PATH' => '', 'HGB_MISSING_TEST' => nil, 'BUNDLE_GEMFILE' => "#{root}/Gemfile" }
  File.write(entry, <<~'RUBY')
    class Router
      def initialize(options = {})
        @prefix = options.fetch(:prefix, 'item')
      end
      def call(env)
        return [404, {}, []] if !['/a', '/b'].include?(env['PATH_INFO'])
        env['seen'] = true
        [200, {'content-type' => 'text/plain'}, [@prefix, env['PATH_INFO'], env['QUERY_STRING']]]
      end
    end
    APP = Router.new
  RUBY
  ['/a?one?two', '/b', '/unknown'].zip([[200, { 'content-type' => 'text/plain' }, 'item/aone?two'], [200, { 'content-type' => 'text/plain' }, 'item/b'], [404, {}, '']]).each do |target, expected|
    out, err, status = Open3.capture3(env, *cmd, '--get', target)
    raise err unless status.success?
    raise out unless JSON.parse(out).values_at('status', 'headers', 'body') == expected
  end
  File.write(entry, <<~'RUBY')
    def count(h = {})
      h[:a] = 1 if !h.key?(:a)
      h[:a] = h[:a] + 1
      h.fetch(:a)
    end
    def valid?(data)
      data.is_a?(Hash) && data.key?('all')
    end
    h = {
      a: 'symbol', 'a' => 'string',
      'all' => nil, b: { active: false },
    }
    puts valid?(nil), valid?(h), valid?({all: true}), valid?([])
    puts h[:a], h['a'], h[:b].fetch(:active, true), count, count
    puts [nil, false, 3].at(-1), [1][-2], [1][1], ['1'].include?(1)
    puts false && never(1, {}) || 7, true || never && never, 0 && !false
    puts ENV.fetch('HGB_MISSING_TEST', 'no'), File.exist?(__FILE__)
    ENV['HGB_MISSING_TEST'] = 'local'
    puts ENV.fetch('HGB_MISSING_TEST')
  RUBY
  expected, err, status = Open3.capture3(env, RbConfig.ruby, '--disable-gems', entry)
  raise err unless status.success?
  out, err, status = Open3.capture3(env, *cmd)
  raise "#{err}\n#{out} vs #{expected}" unless status.success? && out == expected
  { '[200, {}]' => 'return [status, headers, body]', '[99, {}, []]' => 'outside 100..599',
    '[200, {x: 1}, []]' => 'String header name', '[200, {}, [1]]' => 'String body chunk' }.each do |response, message|
    File.write(entry, "class Endpoint\n  def self.call(env)\n    #{response}\n  end\nend\nAPP = Endpoint\n")
    out, err, status = Open3.capture3(env, *cmd, '--get', '/')
    raise err unless status.exitstatus == 1 && err.include?(message) && out.empty?
  end
  File.write(entry, "class PrivateApp\n  private\n  def call(env)\n    [200, {}, []]\n  end\nend\nAPP = PrivateApp.new\n")
  _, err, status = Open3.capture3(env, *cmd, '--get', '/')
  raise err unless status.exitstatus == 1 && err.include?("private method 'call'")
  File.write(entry, "require 'bundler/setup' if File.exist?(ENV.fetch('BUNDLE_GEMFILE', nil))\n")
  File.write("#{root}/Gemfile", "raise 'not for evaluation'\n")
  File.write("#{root}/Gemfile.lock", "\nGIT\n  remote: confidential.example\n")
  _, err, status = Open3.capture3(env, *cmd)
  raise err unless status.exitstatus == 1 && err.include?('Gemfile.lock:2: unsupported lockfile source GIT') && !err.include?('confidential.example')
end
