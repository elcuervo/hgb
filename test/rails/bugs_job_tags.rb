# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-tagged-jobs') do |root|
  Dir.mkdir("#{root}/app")
  Dir.mkdir("#{root}/lib")
  File.write("#{root}/lib/job.rb", <<~'RUBY')
    class Job < ActiveJob::Base
    end
  RUBY
  batch = "#{root}/lib/batch.rb"
  File.write(batch, <<~'RUBY')
    class Batch
      def self.perform_later(*args)
        perform_async(*JSON.load(JSON.dump(args)))
      end
      def perform(rows)
        reduce rows.map { |row| map(*row) }
      end
      def map(*args)
        return args.first if args.size == 1
        args
      end
    end
  RUBY
  File.write("#{root}/app/jobs.rb", <<~'RUBY')
    class Invoice < ApplicationRecord; end
    class Receipt < ApplicationRecord; end
    class Update < Job
      def perform(id, kind)
        @kind = kind
        record = lookup(id, kind)
        url = location(record)
        score = fetch(url)
        record.update(:score, score)
      end
      def lookup(id, kind)
        case kind
        when 'invoice' then Invoice.find(id)
        when 'receipt' then Receipt.find(id)
        end
      end
      def location(record)
        case record
        when Invoice then record.url
        when Receipt then record.url
        end
      end
      def fetch(url)
        Client.get(url)
      end
    end
    class Updates < Batch
      def reduce(rows)
        rows.each do |id, kind|
          Update.perform_now(id, kind)
        end
      end
    end
  RUBY
  producers = "#{root}/app/request.rb"
  File.write(producers, <<~'RUBY')
    class Request
      def enqueue
        Updates.perform_later(1, "invoice")
        Updates.perform_later(2, "receipt")
      end
    end
  RUBY
  hgb = File.expand_path(ARGV.fetch(0))
  scan = lambda do
    env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/no/prism', 'HGB_RAILS_RUBY' => '/no/ruby' }
    out, err, status = Open3.capture3(env, hgb, 'verify', root, '--bugs', '--runtime', 'blood', '--json')
    raise err unless status.success?
    report = JSON.parse(out)
    raise report.inspect unless report['files'] == 2 && report['skipped'].empty? && report['issues'].empty?
    f = report['findings'].find { |row| row['method'] == 'perform' && row['kind'] == 'nil-return' }
    raise report.inspect unless f
    f
  end
  proof = scan.call
  raise proof.inspect unless proof['verdict'] == 'PROVED' && proof['inputs'].empty?
  trace = proof['trace'].join("\n")
  %w[request.rb:L3 request.rb:L4 Invoice.find Receipt.find lib/batch.rb: Update.perform_now].each do |fact|
    raise proof.inspect unless trace.include?(fact)
  end

  module ActiveJob
    class Base
      def self.perform_now(*args) = new.perform(*args)
    end
  end
  class ApplicationRecord
    def self.find(id) = new(id)
    def initialize(id) = @id = id
    def url = "#{self.class}/#{@id}"
    def update(key, value) = (Client.saved[url] = [key, value])
  end
  class Client
    def self.get(url) = url.length
    def self.saved = @saved ||= {}
  end
  load "#{root}/lib/job.rb"
  load batch
  class Batch
    def self.rows = @rows ||= []
    def self.perform_async(*args) = rows << args
  end
  load "#{root}/app/jobs.rb"
  load producers
  Request.new.enqueue
  Updates.new.perform(Updates.rows)
  raise Client.saved.inspect unless Client.saved == { 'Invoice/1' => [:score, 9], 'Receipt/2' => [:score, 9] }
  begin
    Update.perform_now(3, 'other')
    raise 'unmatched direct input should fail in the client'
  rescue NoMethodError => e
    raise unless e.receiver.nil? && e.name == :length
  end

  File.write(batch, File.read(batch).sub('map(*row)', 'map(*row.reverse)'))
  raise 'reordered batch' unless scan.call['verdict'] == 'REVIEW'
  File.unlink(batch)
  raise 'missing transport' unless scan.call['verdict'] == 'REVIEW'
end
