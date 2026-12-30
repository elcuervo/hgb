# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'
require 'uri'

Dir.mktmpdir('hgb-guards') do |dir|
  source = <<~'RUBY'
    module Mode
      def locked?
        locked
      end
      def locked(value = nil)
        return @locked if value.nil?
        @locked = !!value
      end
    end
    class Store
      class << self
        include Mode
        def save(refresh: false)
          return if locked?
          batch(refresh: refresh) { |rows| rows << 1 }.first
        end
        def batch(refresh: false, quiet: true)
          return if locked?
          rows = []
          yield rows
          rows
        end
      end
    end
    class Form
      attr_reader :params, :context
      def initialize(params, context)
        @params = params
        @context = context
      end
      def account
        return unless params[:account]
        params[:account]
      end
      def show
        account.title
      end
      def file
        return nil if context.upload.nil?
        context.upload[:file]
      end
      def input
        context.url || context.path || file.read
      end
      def listing
        @view = params[:view]
        @n = rows.count
        @result = rows.take(1)
      end
      def rows(kind = @view)
        base = context_rows
        @rows ||= case kind
                  when 'all' then base
                  when 'some' then base.compact
                  end
      end
      def context_rows
        [1, 2]
      end
      def member
        @member ||= case params[:kind]
                    when 'registered' then params[:member]
                    else nil
                    end
      end
      def allowed
        @context.enabled? && member.active? && params[:kind] == 'registered'
      end
      def url
        @url ||= URI.parse(@context.url.to_s)
      rescue URI::InvalidURIError
        nil
      end
      def validate
        return :invalid if url.nil?
        return :invalid if url.scheme != 'https'
        url.path
      end
      def row
        @row ||= context.rows.find_by(code: 1)
      end
      def ready?
        row&.complete? || row&.pending?
      end
      def display
        return row.title if ready?
        :absent
      end
      def drop(name)
        queue = Sidekiq::Queue.new(name.strip)
        queue.find { |job| job.id == 1 }.delete
      end
      def find
        @result = Record.find_by(id: 1)
        page = params.fetch(:page, 1).to_i
        title = @result.title.strip
        [page, title]
      end
    end
    class Record
      def self.find_by(id:)
        [].find { |record| record.id == id }
      end
    end
    class Rows < Array
      def find_by(code:)
        find { |row| row.code == code }
      end
    end
  RUBY
  path = File.join(dir, 'guards.rb')
  File.write(path, source)
  env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/no/prism', 'HGB_RAILS_RUBY' => '/no/ruby' }
  raw, err, status = Open3.capture3(env, ARGV.fetch(0), 'verify', path, '--bugs', '--runtime', 'blood', '--json')
  raise "#{raw}\n#{err}" unless status.success?
  findings = JSON.parse(raw).fetch('findings')
  cases = findings.to_h { |f| [f.fetch('method'), f] }
  sandbox = Module.new
  sandbox.module_eval(source, path)
  store = sandbox.const_get(:Store)
  race = cases.fetch('self.save')
  raise race.inspect unless race['verdict'] == 'COUNTEREXAMPLE' && race['inputs'] == [0, 1]
  initial, changed = race['inputs'].map(&:positive?)
  store.locked(initial)
  raise unless store.save == 1
  # Switch the flag after the caller's check but before the callee reads it.
  hook = TracePoint.new(:call) { |t| store.locked(changed) if t.self == store && t.method_id == :batch }
  begin
    hook.enable { store.save }
    raise race.inspect
  rescue NoMethodError => e
    raise unless e.name == :first && e.receiver.nil?
  end
  raise unless store.save.nil?
  context = Struct.new(:url, :path, :upload, :enabled?, :rows).new(nil, nil, nil, true, sandbox.const_get(:Rows).new)
  form = sandbox.const_get(:Form).new({}, context)
  { 'show' => :title, 'input' => :read, 'member' => :active?, 'find' => :title }.each do |name, method|
    f = cases.fetch(name)
    raise f.inspect unless f['verdict'] == 'COUNTEREXAMPLE' && f['inputs'] == [0]
    begin
      form.public_send(name == 'member' ? :allowed : name)
      raise f.inspect
    rescue NoMethodError => e
      raise unless e.name == method && e.receiver.nil?
    end
  end
  listing = findings.select { |f| f['method'] == 'listing' }.sort_by { |f| f['line'] }
  raise listing.inspect unless listing.map { |f| f['verdict'] } == %w[COUNTEREXAMPLE PROVED]
  begin
    form.listing
    raise listing.inspect
  rescue NoMethodError => e
    raise unless e.name == :count && e.receiver.nil?
  end
  form.params[:view] = 'all'
  raise unless form.listing == [1]
  queue = cases.fetch('drop')
  raise queue.inspect unless queue['verdict'] == 'COUNTEREXAMPLE' && queue['inputs'] == [0]
  begin
    Array.new(queue['inputs'].first).find { raise 'unexpected job' }.delete
    raise queue.inspect
  rescue NoMethodError => e
    raise unless e.name == :delete && e.receiver.nil?
  end
  %w[row url].each { |key| raise cases.inspect unless cases.fetch(key)['verdict'] == 'PROVED' }
  context.url = 'bad url'
  raise unless form.validate == :invalid && form.display == :absent
  context.url = 'https://example.org/hit'
  context.rows << Struct.new(:code, :complete?, :pending?, :title).new(1, false, true, 'saved')
  raise unless form.validate == '/hit' && form.display == 'saved'
  context.rows.clear
  raise unless form.display == 'saved'
end
