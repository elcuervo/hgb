# frozen_string_literal: true

# RAILS_ENV=test ./ledger-host runner "$PWD/bench/harnesses/rails_batch.rb"
# Only the runner process gets a benchmark route and an in-memory SQLite DB.
abort 'use RAILS_ENV=test and a native Ledger host' unless Rails.env.test? && defined?(HgbNative::Batch)

module LedgerBatch
  SIZES = [1, 8, 64, 1024].freeze
  MODES = %w[ruby scalar batch].freeze
  RUNS = Integer(ENV.fetch('HGB_BATCH_RUNS', '9'))
  WARMUPS = Integer(ENV.fetch('HGB_BATCH_WARMUPS', '3'))
  ROWS = Integer(ENV.fetch('HGB_BATCH_ROWS', '8192'))
  raise 'invalid benchmark settings' unless RUNS.positive? && WARMUPS >= 0 && ROWS.positive?

  # Bind both scalar methods once. The ordinary pricing method is the one
  # immediately below the native prepend, from the same verified source file.
  SCALAR = Pricing.method(:total)
  RUBY = SCALAR.super_method
  raise 'expected native Pricing.total' unless SCALAR.owner == HgbNative && RUBY&.owner == Pricing.singleton_class

  class Order < ActiveRecord::Base
    self.table_name = 'batch_orders'
  end

  def self.totals(mode, rows)
    return HgbNative::Batch.total(rows) if mode == 'batch'

    price = mode == 'scalar' ? SCALAR : RUBY
    rows.map { |p, quantity, waived| price.call(p, quantity, waived) }
  end

  class OrdersController < ActionController::API
    def index
      rows = Order.uncached do
        Order.order(:id).limit(Integer(params.fetch(:count))).pluck(:price, :quantity, :waived)
      end
      render json: LedgerBatch.totals(params.fetch(:mode), rows)
    end
  end

  def self.now
    Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
  end

  def self.median(samples)
    sorted = samples.sort
    (sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2]).fdiv(2).round(1)
  end

  def self.compare(session, rows)
    size = rows.length
    repeat = (ROWS + size - 1) / size
    expected = totals('ruby', rows)
    json = expected.to_json
    dispatch = MODES.to_h { |mode| [mode, []] }
    request = MODES.to_h { |mode| [mode, []] }
    conversion = []
    native = []
    (WARMUPS + RUNS).times do |round|
      # Rotate order to limit JIT/GC and request-cache bias. Keep the timer
      # probes separate from the normal, uninstrumented dispatch measurements.
      MODES.rotate(round % MODES.length).each do |mode|
        raise "#{mode}: dispatch mismatch" unless totals(mode, rows) == expected
        start = now
        repeat.times { totals(mode, rows) }
        elapsed = now - start
        dispatch[mode] << elapsed.fdiv(repeat) if round >= WARMUPS

        path = "/hgb-batch/#{mode}/#{size}"
        start = now
        session.get(path)
        elapsed = now - start
        response = session.response
        raise "#{mode}: #{response.status} #{response.body}" unless response.status == 200 && response.body == json
        request[mode] << elapsed if round >= WARMUPS
      end
      measured, marshal_ns, blood_ns = HgbNative::BatchTiming.total(rows)
      raise 'timed dispatch mismatch' unless measured == expected
      next if round < WARMUPS

      conversion << marshal_ns
      native << blood_ns
    end
    { rows: size, calls_per_sample: repeat, dispatch_ns: dispatch.transform_values { |v| median(v) },
      batch_conversion_ns: median(conversion), batch_native_ns: median(native),
      request_ns: request.transform_values { |v| median(v) } }
  end

  def self.run
    # Do not read, truncate or seed the app database.
    ActiveRecord::Base.establish_connection(adapter: 'sqlite3', database: ':memory:')
    ActiveRecord::Base.connection_pool.with_connection do |db|
      db.create_table(:batch_orders) do |t|
        t.integer :price, :quantity
        t.boolean :waived
      end
    end
    rows = Array.new(SIZES.max) { |i| [125 + i, 1 + i % 17, i % 7 == 3] }
    Order.insert_all!(rows.map { |price, quantity, waived| { price:, quantity:, waived: } })
    Rails.application.routes.draw do
      get 'hgb-batch/:mode/:count', to: 'ledger_batch/orders#index'
    end
    session = ActionDispatch::Integration::Session.new(Rails.application)
    results = SIZES.map { |size| compare(session, rows.first(size)) }
    puts JSON.pretty_generate(engine: RUBY_DESCRIPTION, rails: Rails.version, warmups: WARMUPS, runs: RUNS,
                              database: 'sqlite3 :memory: (uncached)', median_per_batch: results)
  end
end

LedgerBatch.run
