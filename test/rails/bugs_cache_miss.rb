# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-cache-miss') do |root|
  helper = <<~'RUBY'
    module Storage
      def fetch(key)
        Rails.cache.fetch(key) do
          round_trip { yield }.tap { |v| @seen = v } if block_given?
        end
      end
      def round_trip
        MessagePack.load(MessagePack.dump(yield))
      end
    end
  RUBY
  reader = <<~'RUBY'
    class Card
      include Storage
      def source
        @source ||= fetch(:item) do
          { id: 8 }
        end
      end
      def select_fields(row)
        return unless row
        @data = row.slice(:id).merge(active: true)
      end
      def data
        @data ||= select_fields(source)
      end
      def number = data[:id]
      def active = data[:active]
    end
  RUBY
  File.write("#{root}/storage.rb", helper)
  env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/not-found', 'HGB_RAILS_RUBY' => '/not-found' }
  shadowed = <<~RUBY
    module Admin
      module Storage
        def fetch(key)
          Rails.cache.fetch(key) { nil }
        end
      end
      #{reader}
    end
  RUBY
  [reader, reader.sub('{ id: 8 }', 'nil'), shadowed].each do |source|
    File.write("#{root}/card.rb", source)
    out, err, status = Open3.capture3(env, File.expand_path(ARGV.fetch(0)), 'verify', root, '--bugs', '--runtime', 'blood', '--json')
    raise "#{out}\n#{err}" unless status.success?
    report = JSON.parse(out)
    raise report.inspect unless report['skipped'].empty? && report['issues'].empty?
    caches = report.fetch('findings').select { |f| f['kind'] == 'nil-cache' }
    raise caches.inspect unless caches.one? && caches.first['inputs'].empty?
    finding = caches.first

    # Exercise the declared contracts, not a Rails deployment: fetch a key
    # from a real Hash and round-trip plain data with Ruby's built-in codec.
    sandbox = Module.new
    sandbox.const_set(:Rails, Struct.new(:cache).new({}))
    sandbox.const_set(:MessagePack, Marshal)
    sandbox.module_eval(helper)
    sandbox.module_eval(source)
    if source == reader
      raise finding.inspect unless finding['verdict'] == 'PROVED' && finding['detail'].include?('Cache hits are not covered')
      card = sandbox::Card.new
      raise unless card.number == 8 && card.active == true
      sandbox::Rails.cache[:item] = nil
    else
      raise finding.inspect unless finding['verdict'] == 'REVIEW'
    end
    begin
      klass = source == shadowed ? sandbox::Admin::Card : sandbox::Card
      klass.new.number
      raise 'a stored nil or nil miss must reach the nil receiver'
    rescue NoMethodError => e
      raise unless e.receiver.nil? && e.name == :[]
    end
  end
end
