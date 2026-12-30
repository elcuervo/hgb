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
  File.write("#{root}/middleware.rb", <<~'RUBY')
    puts 'loaded once'
    module Stack
      class Middleware
        def log(level, message = nil, source = nil, &block); end
        def call(env)
          [env['PATH_INFO'], log(1), log(2, 'msg'), log(3, 'msg', 'app')].join(':')
        end
      end
    end
  RUBY
  File.write(entry, <<~'RUBY')
    module Stack
      autoload :Unused, 'absent'
      autoload :Middleware, 'middleware'
      def self.build
        Middleware.new
      end
    end
    puts Stack.autoload?(:Middleware)
    puts defined?(Stack::Middleware)
    puts defined?(Unknown::Missing::Name)
    puts Stack.build.call({'PATH_INFO' => '/orders'})
    puts Stack::Middleware.name
    puts Stack.autoload?(:Middleware) == nil
    puts require('middleware')
    puts Stack.autoload?(:Unused)
  RUBY
  loaders = env.merge('RUBYLIB' => root)
  expected, err, status = Open3.capture3(loaders, RbConfig.ruby, '--disable-gems', entry)
  raise err unless status.success?
  out, err, status = Open3.capture3(loaders, *cmd)
  raise "#{err}\n#{out} vs #{expected}" unless status.success? && err.empty? && out == expected

  File.write(entry, "module Stack\n  autoload :Secret, 'absent'\n  private_constant :Secret\nend\nputs Stack::Secret\n")
  _, err, status = Open3.capture3(loaders, *cmd)
  raise err unless status.exitstatus == 1 && err.include?('private constant Stack::Secret')
  File.write(entry, "autoload :Missing, 'middleware'\nputs Missing\n")
  _, err, status = Open3.capture3(loaders, *cmd)
  raise err unless status.exitstatus == 1 && err.include?('uninitialized constant Missing')

  File.write(entry, <<~'RUBY')
    def endpoint(prefix)
      hits = 0
      lambda do |env|
        next [404, {}, ['missing']] unless env['PATH_INFO'] == '/orders'
        hits += 1
        [200, {'content-type' => 'text/plain'}, [prefix, hits.to_s]]
      end
    end
    APP = endpoint('count:')
    other = endpoint('other:')
    puts APP.call({'PATH_INFO' => '/orders'})[2].join
    puts APP.call({'PATH_INFO' => '/other'})[0]
    puts APP.call({'PATH_INFO' => '/orders'})[2].join
    puts other.call({'PATH_INFO' => '/orders'})[2].join
  RUBY
  expected, err, status = Open3.capture3(env, RbConfig.ruby, '--disable-gems', entry)
  raise err unless status.success?
  out, err, status = Open3.capture3(env, *cmd)
  raise "#{err}\n#{out} vs #{expected}" unless status.success? && out == expected && err.empty?

  # A local library with the same feature name must execute its own source.
  Dir.mkdir("#{root}/rack")
  File.write("#{root}/rack/utils.rb", "puts 'local utils'\n")
  File.write(entry, "require 'rack/utils'\n")
  out, err, status = Open3.capture3(loaders, *cmd)
  raise "#{err}\n#{out}" unless status.success? && err.empty? && out == "local utils\n"

  Dir.mkdir("#{root}/sinatra")
  File.write("#{root}/sinatra/base.rb", "puts 'local base'\n")
  File.write(entry, "require 'sinatra/base'\n")
  out, err, status = Open3.capture3(loaders, *cmd)
  raise "#{err}\n#{out}" unless status.success? && err.empty? && out == "local base\n"

  # Optional: run unmodified Rack middleware, not just a Rack-shaped app.
  if ARGV[1]
    loaders['RUBYLIB'] = File.expand_path(ARGV[1])
    File.write(entry, <<~'RUBY')
      require 'rack'
      endpoint = lambda do |env|
        logger = env.fetch(Rack::RACK_LOGGER)
        logger.info('request')
        logger.add(1)
        [200, {Rack::CONTENT_TYPE => 'text/plain'}, [Rack.release, ':', logger.class.name, ':', env[Rack::PATH_INFO]]]
      end
      APP = Rack::NullLogger.new(endpoint)
    RUBY
    ref = "require 'json'; require_relative 'entry'; puts JSON.generate(APP.call({'PATH_INFO' => '/orders'}))"
    expected, err, status = Open3.capture3(loaders, RbConfig.ruby, '--disable-gems', '-e', ref, chdir: root)
    raise err unless status.success?
    code, headers, body = JSON.parse(expected)
    out, err, status = Open3.capture3(loaders, *cmd, '--get', '/orders')
    raise "#{err}\n#{out} vs #{expected}" unless status.success? && err.empty? &&
      JSON.parse(out).values_at('status', 'headers', 'body') == [code, headers, body.join]

    File.write(entry, <<~'RUBY')
      require 'rack'
      require 'rack/mock'
      endpoint = lambda do |env|
        request = Rack::Request.new(env)
        match = %r{\A/reports/(\d+)\z}.match(request.path_info)
        next [404, {}, ['unknown']] unless request.get? && match
        params = request.params
        count = Integer(params['count'], 10, exception: false)
        status = count&.between?(1, 10) ? 200 : 422
        [status, {'X-Record' => match[1]}, [params['user']['name'], ':', count.to_s]]
      end
      client = Rack::MockRequest.new(endpoint)
      paths = ['/reports/07?user[name]=A+B&count=2&count=10', '/reports/8?user[name]=C%2BD&count=2x', '/reports/8x']
      paths.each do |path|
        response = client.get(path)
        puts [response.status, response['x-record'], response.body, response.body, response.errors].inspect
      end

      label = 'initial'
      chunk = 'é'
      headers = {'X-Label' => label}
      parts = [chunk]
      dynamic = lambda do |env|
        env['rack.errors'].write(env['PATH_INFO'])
        [202, headers, parts]
      end
      response = Rack::MockRequest.new(dynamic).get('/dynamic')
      headers['X-Label'] = 'replaced'
      label << '!'
      parts << 'ignored'
      chunk << '?'
      response.write('tail'.freeze)
      puts [response.original_headers['X-Label'], response['x-LABEL'], response.errors, response.cookies.size, response.length].inspect
      response.headers['X-Label'] = 'new'
      cached = response.body
      cached << '!'
      chunk << 'ignored'
      puts [response.get_header('X-LABEL'), response.body, response.original_headers['X-Label']].inspect

      echo = lambda do |env|
        request = Rack::Request.new(env)
        [200, {}, [request.request_method, ':', request.path_info, '?', env['QUERY_STRING'], ':', env['SERVER_NAME']]]
      end
      client = Rack::MockRequest.new(echo)
      puts client.get('/again%20here?a=1#skip').body
      puts client.get('https://other.example/path?b=2').body
      module Rack
        class MockRequest
          def self.parse_uri_rfc2396(uri)
            URI::Parser.new.parse('/rewritten')
          end
        end
        class Request
          def request_method
            'CUSTOM'
          end
        end
      end
      puts client.get('/again').body
    RUBY
    expected, err, status = Open3.capture3(loaders, RbConfig.ruby, entry)
    raise err unless status.success?
    out, err, status = Open3.capture3(loaders, *cmd)
    raise "#{err}\n#{out} vs #{expected}" unless status.success? && err.empty? && out == expected
  end

  if ARGV[2]
    bundle = env.merge('BUNDLE_GEMFILE' => File.expand_path(ARGV[2]), 'BUNDLE_FROZEN' => 'true',
                       'BUNDLE_PATH__SYSTEM' => 'true', 'RACK_ENV' => 'test', 'APP_ENV' => nil)
    File.write(entry, <<~'RUBY')
      require 'bundler/setup'
      require 'sinatra/base'
      require 'rack/mock'
      def label(id, who)
        id + ':' + who
      end
      class Orders < Sinatra::Base
        get '/orders/:id' do |id|
          content_type :txt
          halt(409, 'duplicate') if id == 'taken'
          label(params[:id], params['user'][:name])
        end
        get '/orders/:id' do
          'shadowed'
        end
        get '/health' do
          'healthy'
        end
        not_found do
          'no order'
        end
      end
      client = Rack::MockRequest.new(Orders)
      paths = ['/orders/A%20B?id=bad&user[name]=C+D', '/orders/taken', '/orders/taken/', '/health', '/missing']
      paths.each do |path|
        response = client.get(path)
        puts [response.status, response['content-type'], response['content-length'], response['x-frame-options'], response['x-content-type-options'], response['x-cascade'], response.body].inspect
      end
      response = client.head('/health')
      puts [response.status, response['content-length'], response.body].inspect
    RUBY
    expected, err, status = Open3.capture3(bundle, RbConfig.ruby, entry)
    raise err unless status.success?
    out, err, status = Open3.capture3(bundle, *cmd)
    raise "#{err}\n#{out} vs #{expected}" unless status.success? && err.empty? && out == expected
    _, err, status = Open3.capture3(bundle.merge('APP_ENV' => 'production'), *cmd)
    raise err unless status.exitstatus == 1 && err.include?('in-process tests only')

    bundle['HANAMI_ENV'] = 'test'
    Dir.mkdir("#{root}/config")
    Dir.mkdir("#{root}/app")
    Dir.mkdir("#{root}/app/actions")
    Dir.mkdir("#{root}/app/actions/books")
    File.write("#{root}/config/app.rb", <<~'RUBY')
      require 'hanami'
      module Library
        class App < Hanami::App
        end
      end
    RUBY
    File.write("#{root}/config/routes.rb", <<~'RUBY')
      require 'hanami/routes'
      module Library
        class Routes < Hanami::Routes
          get '/books/:id', to: 'books.find_book'
          get '/books/latest', to: 'books.latest'
        end
      end
    RUBY
    File.write("#{root}/app/actions/books/find_book.rb", <<~'RUBY')
      require 'hanami/action'
      module Library
        module Actions
          module Books
            class FindBook < Hanami::Action
              def handle(request, response)
                response.status = 202
                response.body = request.params[:id] + ':' + request.params[:title]
              end
            end
          end
        end
      end
    RUBY
    File.write("#{root}/app/actions/books/latest.rb", <<~'RUBY')
      require 'hanami/action'
      module Library
        module Actions
          module Books
            class Latest < Hanami::Action
              def handle(request, response)
                response.body = 'latest'
              end
            end
          end
        end
      end
    RUBY
    File.write(entry, <<~'RUBY')
      require 'bundler/setup'
      require 'hanami/boot'
      require 'rack/mock'
      client = Rack::MockRequest.new(Hanami.app)
      paths = ['/books/latest', '/books/45?id=12&title=A+B', '/books/A%20B?title=C%2BD', '/missing']
      paths.each do |path|
        response = client.get(path)
        puts [response.status, response['content-type'], response['content-length'], response.body].inspect
      end
    RUBY
    expected, err, status = Open3.capture3(bundle, RbConfig.ruby, entry, chdir: root)
    raise err unless status.success?
    out, err, status = Open3.capture3(bundle, *cmd, chdir: root)
    raise "#{err}\n#{out} vs #{expected}" unless status.success? && err.empty? && out == expected
    _, err, status = Open3.capture3(bundle.merge('HANAMI_ENV' => 'production'), *cmd, chdir: root)
    raise err unless status.exitstatus == 1 && err.include?('in-process tests only')
  end

  File.write(entry, "require 'bundler/setup' if File.exist?(ENV.fetch('BUNDLE_GEMFILE', nil))\n")
  File.write("#{root}/Gemfile", "raise 'not for evaluation'\n")
  File.write("#{root}/Gemfile.lock", "\nGIT\n  remote: confidential.example\n")
  _, err, status = Open3.capture3(env, *cmd)
  raise err unless status.exitstatus == 1 && err.include?('Gemfile.lock:2: unsupported lockfile source GIT') && !err.include?('confidential.example')
end
