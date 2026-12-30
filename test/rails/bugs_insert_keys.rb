# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-insert-keys') do |root|
  Dir.mkdir("#{root}/app")
  Dir.mkdir("#{root}/db")
  Dir.mkdir("#{root}/lib")
  Dir.mkdir("#{root}/config")
  Dir.mkdir("#{root}/config/initializers")
  File.write("#{root}/config/settings.rb", <<~'RUBY')
    Settings.define("Modes") do |opt|
      opt.boolean :reuse, false
    end
  RUBY
  File.write("#{root}/config/initializers/constants.rb", "REUSE = Settings.reuse?\n")
  File.write("#{root}/lib/labels.rb", <<~'RUBY')
    module Labels
      class << self
        def random
          SecureRandom.urlsafe_base64(8)
        end
      end
    end
  RUBY
  File.write("#{root}/db/schema.rb", <<~'RUBY')
    ActiveRecord::Schema.define do
      create_table 'folders' do |t|
        t.string 'title'
      end
      create_table 'entries' do |t|
        t.integer 'folder_id'
        t.integer 'item_id'
        t.index ['folder_id', 'item_id'], unique: true
      end
      create_table 'tickets' do |t|
        t.string 'serial', null: false
        t.string 'code'
        t.index ['serial'], unique: true
      end
      create_table 'badges' do |t|
        t.string 'code'
        t.string 'handle', null: false
        t.integer 'size', null: false
        t.index ['handle'], unique: true
      end
      create_table 'summaries' do |t|
        t.integer 'folder_id', null: false
        t.string 'region', null: false
        t.integer 'group_id', null: false
        t.integer 'total', default: 0
      end
      create_table 'reviews' do |t|
        t.integer 'item_id', null: false
        t.datetime 'closed_at'
        t.index ['item_id'], unique: true, where: '(closed_at IS NULL)'
      end
    end
  RUBY
  File.write("#{root}/app/rows.rb", <<~'RUBY')
    class Folder
      has_many :entries
      has_many :summaries
      def self.fresh(item)
        folder = create!
        folder.entries.find_or_create_by(item_id: item.id)
      end
      def existing(item)
        entries.find_or_create_by(item_id: item.id)
      end
    end
    class Ticket
      def self.issue(code, serial)
        create_with(serial: serial).find_or_create_by(code: code)
      end
      def self.unassigned(code)
        find_or_create_by(code: code)
      end
      def self.coupled(code)
        create_with(serial: code).find_or_create_by(code: code)
      end
    end
  RUBY
  issuer = <<~'RUBY'
    class Issuer
      class << self
        def issue(code)
          return reuse(code) if REUSE
          fresh(code)
        end
        def reuse(code)
          Ticket.find_or_create_by(code: code)
        end
        def fresh(code)
          Ticket.create!(code: code, serial: code)
        end
      end
    end
  RUBY
  File.write("#{root}/app/issuer.rb", issuer)
  labels = <<~'RUBY'
    module Labelled
      extend ActiveSupport::Concern
      included do
        validates :handle, uniqueness: true
        before_validation :label
      end
      def label
        return if handle.present?
        text = Labels.random
        while self.class.unscoped.exists?(handle: text)
          text = Labels.random
        end
        self.handle = text
      end
    end
    class Badge
      include Labelled
      def self.award(code)
        Badge.find_or_create_by!(code: code) do |r|
          r.size = 3
        end
      end
    end
    class Summary
      def add(count)
        update_columns(total: self.total += count)
      end
    end
    class Sweep
      LIMIT = 2
      def groups(folder)
        folder.items.group(:region, :group_id).pluck(:region, :group_id)
      end
      def sweep(folder)
        groups(folder).map do |region, group_id|
          ActiveRecord::Base.transaction do
            base = folder.items.where(region: region, group_id: group_id)
            count = base.offset(LIMIT).delete_all
            row = folder.summaries.find_or_create_by(region: region, group_id: group_id)
            row.add(count)
          end
        end
      end
    end
    class Review
      belongs_to :item
      def self.request(item)
        row = find_or_initialize_by(item: item)
        row.save!
      end
    end
  RUBY
  File.write("#{root}/app/labels.rb", labels)
  scan = lambda do
    out, err, status = Open3.capture3({ 'PATH' => '' }, File.expand_path(ARGV.fetch(0)), 'verify', root, '--bugs', '--json', '--runtime', 'blood')
    raise "#{out}\n#{err}" unless status.success?
    JSON.parse(out).fetch('findings').select { |f| f['kind'] == 'check-then-insert' }.to_h { |f| [f.fetch('method'), f] }
  end
  findings = scan.call

  # Only these fixture files run in CRuby. Suspend after each actual miss,
  # before applying the defaults, callbacks and constraints at insertion.
  collaborators = <<~'RUBY'
    class Rejected < StandardError; end
    module Settings
      def self.define(name) = yield self
      def self.boolean(name, value)
        define_singleton_method("#{name}?") { value }
      end
    end
    module ActiveRecord
      class Base
        def self.transaction = yield
      end
    end
    module ActiveSupport
      module Concern
        def included(base = nil, &block)
          return base.class_eval(&@setup) if base
          @setup = block
        end
      end
    end
    module SecureRandom
      STREAM = ["\0", "\x01"].each
      def self.urlsafe_base64(size)
        [STREAM.next * size].pack('m0').tr('+/', '-_').delete('=')
      end
    end
    Scope = Struct.new(:model, :scope, :defaults) do
      def find_or_create_by(key)
        model.find_or_create_by(scope.merge(key), defaults)
      end
    end
    class Record < Struct.new(:id, :code, :serial, :folder_id, :item_id, :closed_at, :region, :group_id,
                              :total, :size, :handle, keyword_init: true)
      class << self
        attr_accessor :ids, :callback
        def rows = @rows ||= []
        def find_by(key) = rows.find { |r| key.all? { |k, v| r[k] == v } }
        def exists?(key) = !find_by(key).nil?
        def create_with(attrs) = Scope.new(self, {}, attrs)
        def create!(attrs = {})
          row = new(**attrs)
          yield row if block_given?
          row.save!
          row
        end
        def find_or_initialize_by(key, defaults = {})
          found = find_by(key)
          return found if found
          Fiber.yield key
          new(**defaults.merge(key))
        end
        def find_or_create_by(key, defaults = {})
          row = find_or_initialize_by(key, defaults)
          unless row.id
            yield row if block_given?
            row.save!
          end
          row
        end
        alias find_or_create_by! find_or_create_by
      end
      def save!
        model = self.class
        send(model.callback) if model.callback
        case self
        when Ticket
          raise Rejected if serial.nil? || model.exists?(serial: serial)
        when Entry
          raise Rejected if model.exists?(folder_id: folder_id, item_id: item_id)
        when Review
          raise Rejected if item_id.nil? || (closed_at.nil? && model.exists?(item_id: item_id, closed_at: nil))
        when Badge
          raise Rejected if size.nil? || handle.empty? || model.exists?(handle: handle)
        when Summary
          raise Rejected if [folder_id, region, group_id].include?(nil)
          self.total ||= 0
        end
        self.id = model.ids.next
        model.rows << self
      end
    end
    Entry = Class.new(Record)
    Ticket = Class.new(Record)
    class Folder < Record
      attr_accessor :items
      def self.has_many(name)
        target = { entries: Entry, summaries: Summary }.fetch(name)
        define_method(name) { Scope.new(target, { folder_id: id }, {}) }
      end
    end
    class Review < Record
      def self.belongs_to(name)
        define_singleton_method(:find_or_initialize_by) do |key|
          super({ :"#{name}_id" => key.fetch(name).id })
        end
      end
    end
    class Badge < Record
      class Text < String
        def present? = !empty?
      end
      def handle = Text.new(self[:handle].to_s)
      def self.unscoped = self
      def self.validates(field, uniqueness:)
        raise unless field == :handle && uniqueness
      end
      def self.before_validation(name) = self.callback = name
    end
    class Summary < Record
      def update_columns(total:)
        self.total = total
      end
    end
    Items = Struct.new(:rows, :selected) do
      def group(*fields) = Items.new(rows, rows.uniq { |row| row.values_at(*fields) })
      def pluck(*fields)
        keys = selected.map { |row| row.values_at(*fields) }
        Fiber.yield keys
        keys
      end
      def where(key) = Items.new(rows, rows.select { |row| key <= row })
      def offset(n) = Items.new(rows, selected.drop(n))
      def delete_all
        rows.delete_if { |row| selected.include?(row) }
        selected.size
      end
    end
  RUBY
  load_app = lambda do
    app = Module.new
    app.module_eval(collaborators)
    %w[config/settings.rb config/initializers/constants.rb lib/labels.rb app/rows.rb app/labels.rb app/issuer.rb].each do |path|
      app.module_eval(File.read("#{root}/#{path}"), path)
    end
    app
  end
  app = load_app.call
  ids = findings.fetch('self.issue').fetch('inputs')
  raise ids.inspect unless ids.size == 2 && ids.uniq.size == 2
  remove_details = lambda do |workers, folder|
    raise unless workers.map(&:resume) == [[['west', 5]], [['west', 5]]]
    folder.items.rows.clear
  end
  replay = lambda do |name, model, verdict, outcomes, sweep: nil, &call|
    finding = findings.fetch(name)
    raise finding.inspect unless finding['verdict'] == verdict && !finding.fetch('evidence').empty?
    inputs = verdict == 'COUNTEREXAMPLE' ? finding.fetch('inputs') : ids
    raise finding.inspect unless inputs.size == 2 && inputs.uniq.size == 2
    model.ids = inputs.each
    model.rows.clear
    workers = inputs.map do |id|
      Fiber.new do
        call.call(id)
        :saved
      rescue app::Rejected
        :rejected
      end
    end
    remove_details.call(workers, sweep) if sweep
    misses = workers.map(&:resume)
    raise misses.inspect unless misses.all?(Hash) && model.rows.empty?
    raise finding.inspect unless workers.map(&:resume) == outcomes
    rows = model.rows
    raise rows.inspect unless rows.map(&:id) == inputs.take(outcomes.count(:saved))
    raise misses.inspect unless rows.zip(misses).all? { |row, key| key.all? { |k, v| row[k] == v } }
    raise misses.inspect unless misses.uniq.one? == (name != 'self.fresh')
    rows
  end
  both = %i[saved saved]
  one = %i[saved rejected]
  tickets = replay.call('self.issue', app::Ticket, 'COUNTEREXAMPLE', both) { |id| app::Ticket.issue('shared', id.to_s) }
  raise tickets.inspect unless tickets.map(&:serial) == ids.map(&:to_s) && tickets.all? { |r| r.code == 'shared' }
  replay.call('self.unassigned', app::Ticket, 'REVIEW', %i[rejected rejected]) { app::Ticket.unassigned('shared') }
  replay.call('self.coupled', app::Ticket, 'REVIEW', one) { app::Ticket.coupled('shared') }
  item = Struct.new(:id).new(8)
  app::Folder.ids = ids.each
  replay.call('self.fresh', app::Entry, 'PROVED', both) { app::Folder.fresh(item) }
  folder = app::Folder.new(id: 7)
  replay.call('existing', app::Entry, 'PROVED', one) { folder.existing(item) }
  replay.call('self.request', app::Review, 'PROVED', one) { app::Review.request(item) }
  badges = replay.call('self.award', app::Badge, 'COUNTEREXAMPLE', both) { app::Badge.award('shared') }
  raise badges.inspect unless badges.map(&:handle) == %w[AAAAAAAAAAA AQEBAQEBAQE] && badges.all? { |r| r.size == 3 }

  # An independent commit clears the details after both plucks, before
  # either transaction starts. Both deletes must then affect zero rows.
  with_details = lambda do |env|
    folder = env::Folder.new(id: 7)
    folder.items = env::Items.new(Array.new(3) { { region: 'west', group_id: 5 } })
    folder
  end
  folder = with_details.call(app)
  summaries = replay.call('sweep', app::Summary, 'COUNTEREXAMPLE', both, sweep: folder) do
    raise unless app::Sweep.new.sweep(folder) == [0]
  end
  raise summaries.inspect unless summaries.all? { |r| [r.folder_id, r.region, r.group_id, r.total] == [7, 'west', 5, 0] }

  mode = findings.fetch('self.reuse')
  raise mode.inspect unless mode['verdict'] == 'PROVED' && mode['evidence'].include?('no override')
  app::Ticket.rows.clear
  app::Ticket.ids = ids.each
  ticket = app::Issuer.issue('shared')
  raise ticket.inspect unless ticket.serial == 'shared' && app::Ticket.rows == [ticket]

  query = 'folder.items.group(:region, :group_id).pluck(:region, :group_id)'
  File.write("#{root}/app/labels.rb", labels.sub(query, "[].tap do\n      #{query}\n    end"))
  File.write("#{root}/app/issuer.rb", issuer.sub('class Issuer', "class Issuer\n  REUSE = true"))
  controls = scan.call
  raise controls.inspect unless %w[sweep self.reuse].all? { |name| controls.fetch(name)['verdict'] == 'REVIEW' }
  changed = load_app.call
  changed::Ticket.ids = ids.each
  existing = changed::Ticket.create!(code: 'shared', serial: 'original')
  raise unless changed::Issuer.issue('shared').equal?(existing) && changed::Ticket.rows == [existing]
  folder = with_details.call(changed)
  workers = 2.times.map { Fiber.new { changed::Sweep.new.sweep(folder) } }
  remove_details.call(workers, folder)
  raise unless workers.map(&:resume) == [[], []] && changed::Summary.rows.empty?
end
