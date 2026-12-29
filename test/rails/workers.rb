# frozen_string_literal: true

require 'tmpdir'
require 'open3'
require 'json'

Dir.mktmpdir('hgb-workers') do |root|
  Dir.mkdir("#{root}/app")
  Dir.mkdir("#{root}/queues")
  File.write("#{root}/queues/high.yml", ":queues:\n  - [important, 2]\n  - tasks\n")
  file = "#{root}/app/jobs.rb"
  File.write(file, <<~RUBY)
    raise 'verifier ran the app'
    module Billing
      class SendJob < Service::Job
        queue_as :important
        def perform(id, template = nil, to:, locale: nil); end
      end
      class Archive < ApplicationJob
        queue_as 'tasks'
        def perform(options); end
      end
      class Notify < ActiveJob::Base
        def perform(id, *tags, **options); end
      end
      SendJob.perform_later(1, to: nil)
      Archive.perform_now(event: 'paid')
      ::Billing::Notify.perform_later(1, 2, 3, target: 'account')
      Other.perform_now(1)
      class Chunk < ApplicationJob
        include Iteration
        def build_enumerator(batch, cursor:); end
        def each_iteration(item, batch); end
      end
      Chunk.perform_now(3)
    end
  RUBY
  check = lambda do |expected|
    out, err, status = Open3.capture3(ARGV.fetch(0), 'verify', root, '--workers', '--queues', 'queues', '--worker-base', 'Service::Job', '--iteration-module', 'Iteration', '--json')
    raise "#{out}\n#{err}" unless status.exitstatus == expected
    JSON.parse(out)
  end
  report = check.call(0)
  raise report.inspect unless report.values_at('checked', 'outside', 'queues') == [4, 1, 2]
  File.write("#{root}/app/caller.rb", <<~RUBY)
    class Invalid < ApplicationJob
      include Iteration
      def build_enumerator(batch, cursor:); end
      def each_iteration(item); end
    end
  RUBY
  report = check.call(1)
  raise report.inspect unless report['errors'].first.include?('caller.rb:4:3: Invalid#each_iteration')
  File.write("#{root}/app/caller.rb", "Billing::SendJob.perform_later(*values)\n")
  report = check.call(2)
  raise report.inspect unless report['issues'].first.include?('caller.rb:1:1: Billing::SendJob#perform')
  File.write("#{root}/app/caller.rb", "Billing::SendJob.perform_now(foo: 2)\nBilling::SendJob.perform_later(1, 2, 3, to: nil)\n")
  File.write("#{root}/queues/high.yml", "queues: [tasks]\n")
  errors = check.call(1)['errors'].join("\n")
  ['jobs.rb:4:5', "queue 'important'", 'caller.rb:1:1', 'jobs.rb:5:5', 'missing keyword: to', 'unknown keyword: foo', 'received 0 positional', 'received 3 positional'].each do |part|
    raise errors unless errors.include?(part)
  end
  File.write("#{root}/app/caller.rb", "Billing::SendJob.perform_now(\n")
  File.write("#{root}/queues/high.yml", "queues: [<%= unknown %>]\n")
  report = check.call(2)
  raise report.inspect unless report['errors'].empty? && report['issues'].any? { |i| i.include?('caller.rb:') }
end
