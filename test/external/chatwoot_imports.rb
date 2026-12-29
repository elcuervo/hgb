# frozen_string_literal: true

# Opt-in, trusted upstream checkout only. Starts a disposable server with a
# private Unix socket. No Rails boot, external database or Intercom requests.
require 'active_record'
require 'active_support/testing/time_helpers'
require 'prism'
require 'open3'
require 'tmpdir'
require 'json'
require_relative '../../host/rails/replay'

ROOT = File.expand_path(ARGV.fetch(0))
MODEL = File.join(ROOT, 'app/models/data_import.rb')
HGB = ENV['HGB_BIN'] || File.expand_path('../../hgb', __dir__)
include ActiveSupport::Testing::TimeHelpers

def with_postgres
  Dir.mktmpdir('hgb-pg', '/tmp') do |dir|
    cluster = File.join(dir, 'data')
    system('initdb', '-D', cluster, '-A', 'trust', '-U', 'hgb', '--no-locale', '-E', 'UTF8', out: File::NULL, exception: true)
    system('pg_ctl', '-D', cluster, '-l', File.join(dir, 'server.log'), '-o', "-h '' -k #{dir}", '-w', 'start', exception: true)
    begin
      ActiveRecord::Base.establish_connection(adapter: 'postgresql', host: dir, username: 'hgb', database: 'postgres')
      yield
    ensure
      ActiveRecord::Base.connection_pool.disconnect!
      system('pg_ctl', '-D', cluster, '-m', 'fast', '-w', 'stop', exception: true)
    end
  end
end

class Account < ActiveRecord::Base
  has_many :data_imports
end

class DataImport < ActiveRecord::Base
  belongs_to :account
end

module DataImports
  module Intercom; end
end

def setup_imports
  db = ActiveRecord::Base.connection
  db.create_table(:accounts)
  db.create_table(:data_imports) do |t|
    t.belongs_to :account, null: false
    t.integer :status, default: 0, null: false
    t.string :data_type, null: false
    t.string :source_provider, :source_type, :access_token
    t.jsonb :source_metadata, :cursor, :stats, default: {}, null: false
    t.jsonb :import_types, default: ['contacts'], null: false
    t.datetime :abandoned_at
    t.timestamps
  end
  parsed = Prism.parse_file(MODEL)
  raise 'invalid import model' unless parsed.success?
  nodes = parsed.value.statements.body.grep(Prism::ClassNode).find { |c| c.constant_path.slice == 'DataImport' }.body.body
  # Keep the actual guards, scope, run identifier and validation. Omit unrelated
  # application callbacks, Active Storage, encryption and account setup.
  nodes.each do |node|
    case node
    when Prism::ConstantWriteNode, Prism::DefNode then next if node.is_a?(Prism::DefNode) && node.receiver
    when Prism::CallNode
      next unless %i[enum scope validate].include?(node.name)
    else next
    end
    DataImport.class_eval(node.slice, MODEL, node.location.start_line)
  end
  # Load the community class itself, not the application-level enterprise
  # extension registration that follows it in the same file.
  importer = File.join(ROOT, 'app/services/data_imports/importer.rb')
  definition = Prism.parse_file(importer).value.statements.body.grep(Prism::ClassNode).fetch(0)
  Object.class_eval(definition.slice, importer, definition.location.start_line)
  %w[run_state retry_service placeholder_inbox_builder intercom/source_bucket
     intercom/placeholder_inbox_builder intercom/client intercom/source intercom/importer].each do |name|
    require File.join(ROOT, 'app/services/data_imports', name)
  end
end

LEGACY = { data_type: 'contacts', source_provider: nil }.freeze
INTERCOM = { data_type: 'intercom', source_provider: 'intercom' }.freeze

def abandonment(fields, age, initial)
  out, status = Open3.capture2(HGB, 'verify', MODEL, '--serialized', '--inputs', JSON.generate(fields),
                             '--age', age.to_s, '--initial', initial, '--actions', 'abandon!',
                             '--forbid', 'DataImport.status=abandoned', '--json')
  raise out unless [0, 1].include?(status.exitstatus)
  JSON.parse(out).fetch('results').fetch(0)
end

def check_partitions
  cases = [
    [LEGACY, 899, 'processing', false], [LEGACY, 900, 'processing', true],
    [LEGACY.merge(source_provider: ''), 901, 'pending', true],
    [INTERCOM, 0, 'processing', true], [INTERCOM, 901, 'completed', false],
    [{ data_type: 'freshdesk', source_provider: 'freshdesk' }, 0, 'pending', true],
    [{ data_type: 'contacts', source_provider: 'csv', source_type: 'file' }, 0, 'processing', true]
  ]
  cases.each do |fields, age, initial, allowed|
    record = DataImport.create!(**fields, account: Account.create!, status: initial, updated_at: age.seconds.ago)
    result = abandonment(fields, age, initial)
    raise result.inspect unless result.fetch('verdict') == (allowed ? 'VIOLATED' : 'PROVED')
    if allowed
      Hgb.replay!(result, 'abandon!' => -> { record.abandon! }) { record.reload.status }
    else
      record.abandon!
      raise 'guard changed status' unless record.reload.status == initial
    end
    raise 'timestamp mismatch' unless record.abandoned_at.present? == allowed
  end
  stale = DataImport.create!(**INTERCOM, account: Account.create!, status: :processing)
  DataImport.find(stale.id).update!(status: :completed)
  stale.abandon!
  raise 'stale instance overwrote completion' unless stale.reload.completed? && stale.abandoned_at.nil?

  invalid = DataImport.create!(**INTERCOM, account: Account.create!, status: :processing)
  # The record must still pass the abandonment guard to exercise rollback.
  invalid.update_column(:import_types, ['invalid'])
  begin
    invalid.abandon!
    raise 'invalid write accepted'
  rescue ActiveRecord::RecordInvalid
    raise 'failed write leaked' unless invalid.reload.processing? && invalid.abandoned_at.nil?
  end
  puts "Matched #{cases.size} guarded transitions; stale reload and failed write checked separately"
end

# Pause exactly where the real importer waits for its page. Only the page
# contents and delivery order are supplied by the experiment.
def delayed_page(record)
  source = DataImports::Intercom::Source.new(access_token: nil)
  def source.list_contacts(starting_after:, per_page:)
    Fiber.yield :waiting
  end
  worker = DataImports::Intercom::Importer.new(data_import: DataImport.find(record.id), run_id: record.active_import_run_id, source: source)
  Fiber.new { worker.import_contacts_page }
end

def processing_import
  DataImport.create!(**INTERCOM, account: Account.create!, status: :processing, updated_at: 899.seconds.ago,
                     source_metadata: { active_import_run_id: 'first' }, access_token: 'present',
                     stats: { contacts: { imported: 0, total: 1 } })
end

def check_active_worker
  record = processing_import
  worker = delayed_page(record)
  raise 'page was not requested' unless worker.resume == :waiting
  worker.resume('total_count' => 0, 'data' => [])
  raise 'active worker lost progress' unless record.reload.stats.dig('contacts', 'total') == 0 &&
                                             record.cursor.dig('contacts', 'completed') == true
  puts 'Active worker published its page total and cursor'
end

def late_total(action, page)
  record = processing_import
  worker = delayed_page(record)
  raise 'page was not requested' unless worker.resume == :waiting
  travel 1.second
  if action == :abandon
    result = abandonment(INTERCOM, 900, 'processing')
    Hgb.replay!(result, 'abandon!' => -> { record.abandon! }) { record.reload.status }
  else
    outcome = DataImports::RetryService.new(account: record.account, data_import: record).perform
    raise 'retry did not replace the run' unless outcome == :enqueue && record.reload.pending? && record.active_import_run_id != 'first'
  end
  before = record.reload.attributes.slice('status', 'stats', 'cursor', 'source_metadata', 'updated_at')
  travel 1.second
  worker.resume(page)
  raise 'worker still waiting' if worker.alive?
  after = record.reload.attributes.slice(*before.keys)
  raise 'unexpected status, cursor or run change' unless before.except('stats', 'updated_at') == after.except('stats', 'updated_at')
  totals = [before, after].map { |row| row.dig('stats', 'contacts', 'total') }
  puts "#{action} / #{record.status}: total #{totals.join(' -> ')}, updated_at delta #{after['updated_at'] - before['updated_at']}s"
  before != after
end

with_postgres do
  setup_imports
  travel_to(Time.utc(2026, 1, 1)) do
    check_partitions
    check_active_worker
    findings = %i[abandon retry].select do |action|
      page = { 'data' => [{ 'id' => 'a' }, { 'id' => 'b' }] }
      raise 'control changed progress' if late_total(action, page)
      late_total(action, page.merge('total_count' => 2))
    end
    puts findings.empty? ? 'No stale progress writes' : "VIOLATED: stale progress persisted after #{findings.join(', ')}"
    exit 3 unless findings.empty?
  end
end
