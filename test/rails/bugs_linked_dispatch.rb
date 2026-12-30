# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-dispatch') do |root|
  app = "#{root}/app"
  lib = "#{root}/lib"
  [app, lib, "#{lib}/api"].each { |dir| Dir.mkdir(dir) }
  factory = "#{lib}/api/query_base.rb"
  File.write(factory, <<~'RUBY')
    module API
      class QueryBase
        class << self
          def find(&block)
            Query.new(new, &block)
          end
        end
      end
    end
    class Query
      def initialize(index); end
      def with(key:) = []
      def run = :ok
    end
  RUBY
  File.write("#{lib}/task.rb", <<~'RUBY')
    Task = Interactor.dup
    module Task
      class Context
        def skip!
          @skipped = true
          raise Stop
        end
      end
    end
  RUBY
  source = "#{app}/jobs.rb"
  File.write(source, <<~'RUBY')
    class Index < API::QueryBase
    end
    class Job
      def direct
        query = Index.find { true }
        query.run
      end
      def scope
        Index.find { true }
      end
      def indirect
        scope.run
      end
      def load_row
        Index.find.with(key: 1).first
      end
      def render
        row = load_row
        { result: row.title }
      end
      def repaired
        row = load_row
        row ||= :default
        { result: row.title }
      end
    end
    class Save
      include Task
      before { validate! }
      def validate!
        abort_with(404) unless row
        abort_with(403) if row.expired?
      end
      def abort_with(status)
        context.status = status
        context.fail!(code: status)
      end
      def row
        @row ||= Record.find_by(id: 1)
      end
      def call
        finish
      end
      def finish
        row.save!
      end
    end
    class Lookup
      include Task
      def call
        item = Record.find_by(id: 1)
        token = info(item)
        context.skip! if token.nil?
        item.process
      end
      def info(item)
        return if item.nil?
        item.token
      end
    end
  RUBY
  hgb = File.expand_path(ARGV.fetch(0))
  scan = lambda do
    env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/no/prism', 'HGB_RAILS_RUBY' => '/no/ruby' }
    out, err, status = Open3.capture3(env, hgb, 'verify', app, '--bugs', '--runtime', 'blood', '--json')
    raise err unless status.success?
    report = JSON.parse(out)
    raise report.inspect unless report['files'] == 1 && report['issues'].empty?
    report['findings'].to_h { |f| [f['method'], f] }
  end
  found = scan.call
  %w[direct indirect row call].each do |name|
    raise found.inspect unless found.fetch(name)['verdict'] == 'PROVED'
  end
  raise found.inspect unless found['direct']['trace'].join.include?('lib/api/query_base.rb:')
  miss = found.fetch('render')
  raise miss.inspect unless miss['verdict'] == 'COUNTEREXAMPLE' && miss['inputs'] == [0]
  raise found.inspect if found.dig('repaired', 'verdict') == 'COUNTEREXAMPLE'

  # Run only this fixture, with explicit callback and backend contracts.
  module Interactor
    class Stop < StandardError; end
    class Context
      attr_accessor :status
      def fail!(code:) = raise Stop
    end
    def context = @context ||= Context.new
    module ClassMethods
      attr_reader :guard
      def before(&block) = @guard = block
    end
    def self.included(klass) = klass.extend(ClassMethods)
    def invoke
      instance_exec(&self.class.guard) if self.class.guard
      call
    rescue Stop
      :stopped
    end
  end
  class Record
    def self.find_by(id:) = nil
  end
  load factory
  load "#{lib}/task.rb"
  load source
  raise unless Job.new.direct == :ok && Job.new.indirect == :ok
  raise unless Save.new.invoke == :stopped && Lookup.new.invoke == :stopped
  begin
    Job.new.render
    raise 'expected a missing row'
  rescue NoMethodError => e
    raise unless e.name == :title && e.receiver.nil?
  end

  File.rename("#{lib}/api", "#{root}/other")
  File.symlink("#{root}/other", "#{lib}/api")
  raise 'followed a linked directory' unless scan.call.fetch('direct')['verdict'] == 'REVIEW'
  File.unlink("#{lib}/api")
  Dir.mkdir("#{lib}/api")
  File.symlink("#{root}/other/query_base.rb", factory)
  raise 'followed a linked file' unless scan.call.fetch('direct')['verdict'] == 'REVIEW'
end
