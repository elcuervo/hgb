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
  File.write("#{root}/app/labels.rb", <<~'RUBY')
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
  out, err, status = Open3.capture3({ 'PATH' => '' }, File.expand_path(ARGV.fetch(0)), 'verify', root, '--bugs', '--json', '--runtime', 'blood')
  raise "#{out}\n#{err}" unless status.success?
  rows = JSON.parse(out).fetch('findings').select { |f| f['kind'] == 'check-then-insert' }
  findings = rows.to_h { |f| [f.fetch('method'), f] }

  # Replay two misses in CRuby. Each key extractor represents one unique
  # constraint; nil means the row is outside the partial index.
  duplicate = lambda do |method, pair, lookup, unique|
    same = pair.map { |row| row.values_at(*lookup) }.uniq.one?
    keys = pair.filter_map(&unique)
    allowed = pair.map { |row| row.fetch(:id) }.uniq.size == 2 && keys.uniq == keys
    finding = findings.fetch(method)
    expected = same && allowed ? 'COUNTEREXAMPLE' : 'PROVED'
    raise finding.inspect unless finding.fetch('verdict') == expected && !finding.fetch('evidence').empty?
  end
  ids = findings.fetch('self.issue').fetch('inputs')
  raise ids.inspect unless ids.size == 2 && ids.uniq.size == 2
  duplicate.call('self.issue', ids.map { |id| { id:, code: 'shared', serial: id.to_s } }, [:code], ->(r) { r[:serial] })
  { 'self.unassigned' => [nil, nil], 'self.coupled' => %w[shared shared] }.each do |method, serials|
    # Neither NULL nor two identical strings can satisfy NOT NULL UNIQUE.
    valid = serials.none?(&:nil?) && serials.uniq == serials
    finding = findings.fetch(method)
    raise finding.inspect if valid || finding.fetch('verdict') == 'COUNTEREXAMPLE'
  end
  key = %i[folder_id item_id]
  { 'self.fresh' => ids, 'existing' => [7, 7] }.each do |method, owners|
    pair = ids.zip(owners).map { |id, folder_id| { id:, folder_id:, item_id: 8 } }
    duplicate.call(method, pair, key, ->(r) { r.values_at(*key) })
  end
  duplicate.call('self.request', ids.map { |id| { id:, item_id: 8, closed_at: nil } }, [:item_id],
                 ->(r) { r[:item_id] if r[:closed_at].nil? })

  # Replay the two possible random byte streams, not a probabilistic sample.
  badges = ids.zip(["\0", "\x01"]).map do |id, byte|
    { id:, code: 'shared', size: 3, handle: [byte * 8].pack('m0').tr('+/', '-_').delete('=') }
  end
  duplicate.call('self.award', badges, [:code], ->(r) { r.fetch(:handle) })

  # Each worker already has the group key when a third commit removes
  # its detail rows. Neither subsequent DELETE owns a row lock.
  details = Array.new(3) { ['west', 5] }
  selections = ids.map { details.uniq }
  details.clear
  summaries = ids.zip(selections).map do |id, selection|
    region, group_id = selection.fetch(0)
    deleted = details.drop(2)
    raise deleted.inspect unless deleted.empty?
    { id:, folder_id: 7, region:, group_id:, total: deleted.size }
  end
  duplicate.call('sweep', summaries, %i[folder_id region group_id], ->(_) { nil })

  # Observe which operation Ruby actually dispatches without a database.
  { false => :create!, true => :find_or_create_by }.each do |flag, operation|
    sandbox = Module.new
    sandbox.const_set(:REUSE, flag)
    ticket = sandbox.const_set(:Ticket, Class.new)
    sandbox.module_eval(issuer)
    begin
      sandbox.const_get(:Issuer).issue('shared')
      raise 'expected an unimplemented database operation'
    rescue NoMethodError => e
      raise unless e.receiver == ticket && e.name == operation
    end
  end
  mode = findings.fetch('self.reuse')
  raise mode.inspect unless mode['verdict'] == 'PROVED' && mode['evidence'].include?('no override')
end
