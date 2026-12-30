# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'
require 'date'

Dir.mktmpdir('hgb-lookup-prefix') do |root|
  Dir.mkdir("#{root}/db")
  Dir.mkdir("#{root}/app")
  File.write("#{root}/db/schema.rb", <<~'RUBY')
    ActiveRecord::Schema.define do
      create_table 'offers' do |t|
        t.boolean 'live', default: false
        t.daterange 'window', null: false
      end
      create_table 'entries' do |t|
        t.integer 'offer_id'
      end
    end
  RUBY
  source = <<~'RUBY'
    class Offer < ApplicationRecord
      has_many :entries
      def active? = live && window.cover?(Date.current)
      def paused? = !live && window.cover?(Date.current)
      def first_item = entries.first
      def pair = [first_item.name, first_item.code]
      def newest = entries.recent.first
      def any? = entries.exists?
      def label
        return unless any?
        newest.name
      end
    end
    class Entry < ApplicationRecord
      scope :recent, -> { order(created_at: :desc) }
    end
    class Metric
      def self.<=>(other)
        return if !other.is_a?(Class)
        return false unless other < Metric
        1
      end
      def self.fits(other) = (self <=> other) <= 0
    end
  RUBY
  path = "#{root}/app/offer.rb"
  File.write(path, source)
  env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/not-found', 'HGB_RAILS_RUBY' => '/not-found' }
  out, err, status = Open3.capture3(env, File.expand_path(ARGV.fetch(0)), 'verify', "#{root}/app", '--bugs', '--runtime', 'blood', '--json')
  raise "#{out}\n#{err}" unless status.success?
  report = JSON.parse(out)
  raise report.inspect unless report['skipped'].empty? && report['issues'].empty?
  groups = report['findings'].group_by { |f| f.fetch('method') }
  pair = groups.fetch('pair').sort_by { |f| f['column'] }
  raise pair.inspect unless pair.map { |f| f['verdict'] } == %w[COUNTEREXAMPLE PROVED] && pair.last['detail'].include?('.code')
  raise groups.inspect unless groups.fetch('label').map { |f| f['verdict'] } == ['PROVED']
  comparisons = groups.fetch('self.fits')
  raise comparisons.inspect unless comparisons.map { |f| f['kind'] }.sort == %w[false-comparison nil-return] &&
                                   comparisons.all? { |f| f['verdict'] == 'COUNTEREXAMPLE' }

  # The compiler never loads this file. Replay the declared contracts independently.
  sandbox = Module.new
  sandbox.module_eval(<<~'RUBY')
    class Date < ::Date
      def self.current = new(2026, 1, 2)
    end
    class ApplicationRecord
      attr_accessor :live, :window, :entries
      def self.has_many(*) = nil
      def self.scope(name, action) = Rows.define_method(name, &action)
    end
    class Rows < Array
      def exists? = !empty?
      def order(created_at:) = sort_by(&:created_at).reverse
    end
  RUBY
  sandbox.module_eval(source, path)
  failure = lambda do |receiver, name, &action|
    action.call
    raise "expected #{receiver.inspect}.#{name} to fail"
  rescue NoMethodError => e
    raise unless e.receiver.equal?(receiver) && e.name == name
  end
  offer = sandbox::Offer.new
  offer.entries = sandbox::Rows.new
  failure.call(nil, :name) { offer.pair }
  raise unless offer.label.nil?
  row = Struct.new(:name, :code, :created_at)
  offer.entries.push(row.new('a', 1, 1), row.new('b', 2, 2))
  raise unless offer.pair == ['a', 1] && offer.label == 'b'
  %w[active? paused?].each do |name|
    f = groups.fetch(name).fetch(0)
    raise f.inspect unless f['verdict'] == 'COUNTEREXAMPLE' && f['inputs'].last == 0
    offer.window = nil
    offer.live = f.fetch('inputs').first == 1
    failure.call(nil, :cover?) { offer.public_send(name) }
    offer.live = !offer.live
    raise unless offer.public_send(name) == false
    offer.window = Date.new(2026, 1, 1)..Date.new(2026, 1, 3)
    offer.live = !offer.live
    raise unless offer.public_send(name)
  end
  failure.call(nil, :<=) { sandbox::Metric.fits(0) }
  failure.call(false, :<=) { sandbox::Metric.fits(BasicObject) }
  raise unless sandbox::Metric.fits(Class.new(sandbox::Metric)) == false
end
