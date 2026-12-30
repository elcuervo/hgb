# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-insert-keys') do |root|
  Dir.mkdir("#{root}/app")
  Dir.mkdir("#{root}/db")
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
end
