# frozen_string_literal: true

require 'json'
require 'tmpdir'
require 'fileutils'
require 'open3'
require File.expand_path(ARGV.fetch(1))

HGB = ARGV.fetch(0)

def verify(expected, *args)
  out, err, status = Open3.capture3(HGB, 'verify', *args, '--json')
  raise "#{args.inspect}: exit #{status.exitstatus}\n#{err}\n#{out}" unless status.exitstatus == expected
  JSON.parse(out)
end

Dir.mktmpdir('hgb-rails') do |root|
  FileUtils.mkdir_p("#{root}/app/models")
  FileUtils.mkdir_p("#{root}/db")
  File.write("#{root}/db/schema.rb", <<~RUBY)
    ActiveRecord::Schema[8.1].define do
      create_table 'orders' do |t|
        t.integer 'status', default: 5, null: false
      end
    end
  RUBY
  path = "#{root}/app/models/order.rb"
  source = <<~RUBY
    raise 'target source must never execute'
    class Order < ApplicationRecord
      # @terminal cancelled
      # @actions pay!, cancel!, ship!
      enum :status, { paid: 3, pending: 5, cancelled: 8, shipped: 9 }
      def pay!
        paid! if pending?
      end
      def cancel!
        return false if shipped?
        update!(status: :cancelled)
      end
      def ship!
        self.status = :shipped unless pending?
      end
    end
  RUBY
  File.write(path, source)
  result = verify(1, root).fetch('results').first
  raise result.inspect unless result['initial'] == 'pending' && result['verdict'] == 'VIOLATED'
  raise result.inspect unless result['trace'].map { |s| [s['action'], s['line']] } == [['cancel!', 11], ['ship!', 14]]
  state = 'pending'
  Hgb.replay!(result, 'cancel!' => -> { state = 'cancelled' }, 'ship!' => -> { state = 'shipped' }) { state }
  begin
    Hgb.replay!(result, 'cancel!' => -> {}, 'ship!' => -> {}) { 'pending' }
    raise 'stale witness accepted'
  rescue Hgb::ReplayMismatch
  end

  File.write(path, source.sub('unless pending?', 'if paid?'))
  proof = verify(0, path).fetch('results').first
  raise proof.inspect unless proof['verdict'] == 'PROVED' && proof['detail'].include?('4 reachable states')
  rule = ['--actions', 'pay!', '--terminal', 'Order.status=cancelled']
  unreachable = verify(2, root, *rule).fetch('results').first
  raise unreachable.inspect unless unreachable['detail'].include?('unreachable')
  initial = verify(1, root, '--actions', 'pay!', '--forbid', 'Order.status=pending').fetch('results').first
  raise initial.inspect unless initial['trace'].empty? && initial['verdict'] == 'VIOLATED'
  File.write(path, source.sub('unless pending?', 'if authorized?'))
  raise unless verify(2, root)['issues'].first.include?('authorized?')
  File.write(path, source.sub('unless pending?', 'if other.paid?'))
  raise unless verify(2, root)['issues'].first.include?('other.paid?')
  File.write(path, source.sub('unless pending?', 'if paid?').sub('paid! if', 'publish! if'))
  raise unless verify(2, root)['issues'].first.include?('publish!')

  File.write(path, <<~RUBY)
    class Ticket < ApplicationRecord
      enum :state, %w[open closed].index_by(&:itself), default: :open
      def toggle
        self.state = open? ? :closed : :open
        self.state = :open if open? || !closed?
        save!
      end
    end
  RUBY
  raise unless verify(2, root)['inventory'] == ['Ticket.state']
  cycle = verify(1, root, '--actions', 'toggle', '--terminal', 'Ticket.state=closed')['results'].first
  raise cycle.inspect unless cycle['trace'].map { |s| s['after'] } == %w[closed open]
  raise unless verify(2, path, '--actions', 'missing', '--terminal', 'Ticket.state=closed')['issues'].first.include?('missing')
  File.write(path, source.sub('status: :cancelled', 'status: :cancelled, cancelled_at: Time.current'))
  raise unless verify(1, root)['results'].first['trace'].last['after'] == 'shipped'
  File.write(path, source.sub('status: :cancelled', 'status: :cancelled, cancelled_at: mutate!'))
  raise unless verify(2, root)['issues'].first.include?('mutate!')
  File.write(path, source.sub('unless pending?', 'if paid?') + "\n# @terminal shipped\n")
  raise unless verify(2, root)['issues'].first.include?('directly above')
  guarded = <<~RUBY
    class Shipment < ApplicationRecord
      WAIT = 15.minutes
      FAST = %w[express priority].freeze
      enum :state, %i[queued ready expired], default: :queued

      def fast?
        FAST.include?(tier) && tier == requested
      end

      def eligible?
        queued? && (fast? || (tier.blank? && updated_at <= WAIT.ago))
      end

      def release!
        with_lock { update!(state: :ready, released_at: Time.current) if eligible? }
        reload
      end

      def expire!
        expired! if ready? && updated_at <= WAIT.ago
      end
    end
  RUBY
  File.write(path, guarded)
  policy = [path, '--actions', 'release!', '--forbid', 'Shipment.state=ready']
  legacy = ['--inputs', '{"tier":null}', '--age', '900']
  raise unless verify(2, *policy, *legacy)['issues'].first.include?('with_lock')
  policy << '--serialized'
  raise unless verify(2, *policy, '--inputs', '{"tier":null}')['issues'].first.include?('updated_at')
  raise unless verify(2, *policy, '--age', '900')['issues'].first.include?('tier')
  result = verify(1, *policy, *legacy)['results'].first
  raise result.inspect unless result['trace'].first['after'] == 'ready' && result['assumptions'].include?('900s')
  verify(0, *policy, '--age', '899', '--inputs', '{"tier":" "}')
  verify(1, *policy, '--age', '901', '--inputs', '{"tier":""}')
  verify(1, *policy, '--inputs', '{"tier":"express","requested":"express"}')
  verify(0, *policy, '--inputs', '{"tier":"express","requested":"priority"}')
  # A successful release refreshes updated_at, so immediate expiry is impossible.
  expiry = [path, '--serialized', '--actions', 'release!,expire!', '--forbid', 'Shipment.state=expired', *legacy]
  verify(0, *expiry)
  verify(1, *expiry, '--initial', 'ready')
  File.write(path, guarded.sub('ready? && updated_at <=', 'ready? && updated_at >'))
  raise unless verify(1, *expiry)['results'].first['trace'].map { |s| s['after'] } == %w[ready expired]
  ['eligible?', 'unknown?', 'other.fast?'].each do |guard|
    File.write(path, guarded.sub('queued? &&', "#{guard} &&"))
    raise unless verify(2, *policy, *legacy)['issues'].first.include?(guard)
  end
  File.write(path, guarded.sub('with_lock {', 'with_lock { return if queued?;'))
  verify(2, *policy, *legacy)
  File.write(path, guarded.sub('with_lock {', 'with_lock { |record|'))
  verify(2, *policy, *legacy)
  File.write(path, 'class Unfinished')
  raise if verify(2, root)['issues'].empty?
end
puts 'Rails lifecycle checks passed'
