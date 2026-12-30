# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-entry-proofs') do |dir|
  source = <<~'RUBY'
    class Router
      attr_reader :registry
      def initialize(registry) = @registry = registry
      def display
        @cached || pattern
      rescue StandardError
        :unknown
      end
      def pattern
        routes = registry.routes
        key = routes.recognize('/entry')
        found = routes.entries.detect { |item| item.name == key }
        found.path
      end
    end

    Task = Interactor.dup
    class Upload
      include Task::Organizer
      organize Check, Read
      class Check
        include Task
        def call
          context.skip! if context.url || context.path
          file = context.file
          type = file[:type]
        end
      end
      class Read
        include Task
        def call = input
        def input = context.url || context.path || stream.read
        def stream
          return nil if context.file.nil?
          context.file[:stream]
        end
      end
    end
  RUBY
  path = File.join(dir, 'entry.rb')
  File.write(path, source)
  env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/unavailable', 'HGB_RAILS_RUBY' => '/unavailable' }
  out, err, status = Open3.capture3(env, File.expand_path(ARGV.fetch(0)), 'verify', dir, '--bugs', '--runtime', 'blood', '--json')
  raise "#{err}\n#{out}" unless status.success?
  report = JSON.parse(out)
  raise report.inspect unless report['issues'].empty? && report['skipped'].empty?
  rows = report['findings'].map { |f| f.values_at('method', 'verdict', 'proof_scope') }
  raise rows.inspect unless rows.sort == [%w[input PROVED organizer], %w[pattern PROVED rescued-callers]]

  # Replay only the contracts in this fixture, including the excluded direct calls.
  sandbox = Module.new
  sandbox.module_eval(<<~'RUBY')
    module Interactor
      attr_accessor :context
      module Organizer
        def self.included(base)
          base.define_singleton_method(:organize) do |*stages|
            define_singleton_method(:run) { |ctx| stages.map { |s| s.new.tap { |o| o.context = ctx }.call } }
          end
        end
      end
    end
    class Upload
      class Check; end
      class Read; end
    end
  RUBY
  sandbox.module_eval(source, path)
  nil_error = lambda do |name, &block|
    block.call
    raise "expected nil.#{name}"
  rescue NoMethodError => e
    raise unless e.receiver.nil? && e.name == name
  end
  routes = Struct.new(:entries) { def recognize(path) = path }.new([])
  router = sandbox::Router.new(Struct.new(:routes).new(routes))
  nil_error.call(:path) { router.pattern }
  raise unless router.display == :unknown
  routes.entries << Struct.new(:name, :path).new('/entry', '/:id')
  raise unless router.display == '/:id'

  ctx = Struct.new(:url, :path, :file).new
  nil_error.call(:[]) { sandbox::Upload.run(ctx) }
  nil_error.call(:read) { sandbox::Upload::Read.new.tap { |o| o.context = ctx }.call }
  ctx.file = { type: 'text' }
  nil_error.call(:read) { sandbox::Upload.run(ctx) }
  ctx.file[:stream] = Struct.new(:read).new('body')
  raise unless sandbox::Upload.run(ctx).last == 'body'
end
