# frozen_string_literal: true

require 'date'
require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-input-path') do |root|
  source = <<~'RUBY'
    class Offer < ApplicationRecord
      attr_accessor :enabled, :window
      def opens = window&.first
      def future? = enabled && opens > Date.current
    end

    class Entry < ApplicationRecord
      def available? = true
    end

    class Catalog < ApplicationRecord
      attr_accessor :entry_ids, :archived
      def usable? = !archived? && featured.available?
      def featured = entries.first
      def entries
        @entries ||= Entries.new(self)
      end
      class Entries
        delegate_missing_to :records
        def initialize(parent)
          @catalog = parent
        end
        def records
          @rows ||= Entry.where(id: @catalog.entry_ids)
        end
      end
    end

    class Import
      def run(id, tag)
        @tag = tag
        row = pick(id, tag)
        link = url(row)
        score = check(link)
        row.update(:score, score)
      end
      def pick(id, type)
        case type
        when 'entry' then Entry.find(id)
        end
      end
      def url(row)
        case row
        when Entry then row.link
        end
      end
      def check(link)
        client = Client.new
        result = client.fetch(url: link)
        result.score
      end
    end
  RUBY
  path = File.join(root, 'models.rb')
  File.write(path, source)
  env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/no/prism', 'HGB_RAILS_RUBY' => '/no/ruby' }
  out, err, status = Open3.capture3(env, File.expand_path(ARGV.fetch(0)), 'verify', root, '--bugs', '--runtime', 'blood', '--json')
  raise "#{out}\n#{err}" unless status.success?
  rows = JSON.parse(out).fetch('findings').select { |f| f['kind'] == 'nil-return' }
  expected = { 'future?' => ['COUNTEREXAMPLE', [1, 0]], 'usable?' => ['COUNTEREXAMPLE', [0, 0]], 'run' => ['REVIEW', [0]] }
  raise rows.inspect unless rows.size == expected.size
  rows.each do |f|
    raise f.inspect unless f.values_at('verdict', 'inputs') == expected.fetch(f['method']) && !f.fetch('evidence').empty?
  end
  job = rows.find { |f| f['method'] == 'run' }
  raise job.inspect unless job.fetch('trace').any? { |s| s.include?('passes nil to check') }

  # Keep the record, clock and dependency contracts local to this replay.
  sandbox = Module.new
  sandbox.module_eval(<<~'RUBY')
    class Date < ::Date
      def self.current = new(2025, 1, 1)
    end
    class ApplicationRecord
      def archived? = archived
      def self.where(id:) = id.include?(7) ? [new] : []
    end
    class Catalog < ApplicationRecord
      class Entries
        def self.delegate_missing_to(target)
          define_method(:method_missing) do |name, *args|
            public_send(target).public_send(name, *args)
          end
        end
      end
    end
    class Client
      class << self
        attr_accessor :reject, :received
      end
      def fetch(url:)
        self.class.received = url
        raise ArgumentError, 'missing url' if url.nil? && self.class.reject
        self
      end
      def score = 1
    end
  RUBY
  sandbox.module_eval(source, path)
  nil_send = lambda do |name, &call|
    call.call
    raise "expected nil.#{name}"
  rescue NoMethodError => e
    raise unless e.receiver.nil? && e.name == name
  end

  offer = sandbox::Offer.new
  offer.enabled = true
  nil_send.call(:>) { offer.future? }
  offer.window = (Date.new(2026, 1, 1)..Date.new(2026, 1, 2))
  raise unless offer.future?
  [[], [7]].each do |ids|
    catalog = sandbox::Catalog.new
    catalog.entry_ids = ids
    catalog.archived = false
    if ids.empty?
      nil_send.call(:available?) { catalog.usable? }
    else
      raise unless catalog.usable?
    end
  end

  [true, false].each do |reject|
    sandbox::Client.received = :not_called
    sandbox::Client.reject = reject
    run = -> { sandbox::Import.new.run(7, job.fetch('inputs').first) }
    if reject
      begin
        run.call
        raise 'expected early rejection'
      rescue ArgumentError => e
        raise unless e.message == 'missing url'
      end
    else
      nil_send.call(:update, &run)
    end
    raise unless sandbox::Client.received.nil?
  end
end
