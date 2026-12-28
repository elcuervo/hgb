# frozen_string_literal: true

# Opt-in: run with a Ruby installation containing Rails, its generated app's
# gems, Bundler and development headers. Never touches a user's application.
require 'tmpdir'
require 'open3'
require 'fileutils'
require 'rbconfig'

HGB = File.expand_path(ARGV.fetch(0))
RUBY = RbConfig.ruby
JVM = RUBY_ENGINE == 'jruby'
HOST_COMMAND = [HGB, 'rails', '.', '--runtime', JVM ? 'jruby' : 'cruby'].freeze
ENV[JVM ? 'HGB_JRUBY' : 'HGB_APP_RUBY'] = RUBY
ENV['RAILS_ENV'] = 'test'
ENV.delete('BUNDLE_GEMFILE')
ENV.delete('DATABASE_URL')

def run(*args, failure: nil)
  # JRuby routes a lone command string through the shell, including paths with spaces.
  stdout, stderr, status = Open3.capture3('env', *args)
  return stdout if !failure && status.success?
  return stderr if failure && !status.success? && stderr.include?(failure)
  abort "#{args.join(' ')} exited #{status.exitstatus}:\n#{stdout}#{stderr}"
end

Dir.mktmpdir('hgb-rails-test') do |tmp|
  app = File.join(tmp, 'ledger')
  host = File.join(tmp, 'ledger host')
  run(RUBY, Gem.bin_path('railties', 'rails'), 'new', app, '--quiet', '--skip-git', '--skip-bundle',
      '--skip-bootsnap', '--skip-javascript', '--skip-asset-pipeline', '--skip-kamal', '--skip-thruster',
      '--skip-solid', '--skip-brakeman', '--skip-bundler-audit', '--skip-rubocop', '--skip-dev-gems',
      '--skip-system-test', '--skip-docker', '--skip-ci', '--skip-jbuilder')
  Dir.chdir(app) do
    if JVM
      File.write('Gemfile', <<~'GEMS')
        source 'https://rubygems.org'
        gem 'rails', '~> 8.1.0'
        gem 'activerecord-jdbcsqlite3-adapter', '81.0.pre1'
        gem 'tzinfo-data'
        gem 'puma'
      GEMS
    end
    run(RUBY, Gem.bin_path('bundler', 'bundle'), 'lock', '--local')
    FileUtils.mkdir_p('app/services')
    service = 'app/services/pricing.rb'
    File.write(service, <<~'RUBY')
      class Pricing
        #: (Integer, Integer, bool) -> Integer
        def self.total(price, quantity, waived)
          return 0 if waived
          price * quantity
        end

        #: (Integer) -> bool
        def self.free(amount)
          amount == 0
        end

        #: (Integer, Integer, bool) -> bool
        def self.complimentary(price, quantity, waived)
          free(total(price, quantity, waived))
        end

        #: () -> Integer
        def self.minimum()
          1
        end

        #: (Integer) -> Integer
        def self.labeled(amount)
          label = "cost: #{amount}"
          amount
        end

        #: (Integer) -> bool
        def self.zero_cost(amount)
          free(labeled(amount))
        end
      end
    RUBY
    File.write('app/models/order.rb', "class Order < ApplicationRecord\nend\n")
    File.write('app/controllers/orders_controller.rb', <<~'RUBY')
      class OrdersController < ApplicationController
        def index
          rows = Order.order(:id).limit(Integer(params[:count])).pluck(:price, :quantity, :waived)
          totals = if params[:dispatch] == 'batch'
                     HgbNative::Batch.total(rows)
                   else
                     rows.map { |args| Pricing.total(*args) }
                   end
          render json: totals
        end

        def show
          order = Order.find(params[:id])
          total = Pricing.total(order.price, order.quantity, order.waived)
          render json: { total: total, free: Pricing.free(total) }
        end
      end
    RUBY
    File.write('config/routes.rb', <<~'RUBY')
      Rails.application.routes.draw do
        resources :orders, only: [:index, :show]
      end
    RUBY
    File.write('request.rb', <<~'RUBY')
      def expect_error(klass)
        yield
      rescue klass => error
        error
      else
        raise "expected #{klass}"
      end

      raise unless Rails.application.initialized? && Rails.env.test?
      native = ARGV.fetch(0) == 'native'
      raise 'wrong runtime' unless RUBY_ENGINE == ARGV.fetch(1)
      raise 'argument encoding changed' unless ARGV.fetch(2) == 'café 𐐷'
      if native
        raise unless Pricing.method(:total).owner == HgbNative
        if RUBY_ENGINE == 'jruby'
          bridge = Java::Hgb::Bridge.java_class
          %w[n0 b0].each do |name|
            raise unless bridge.declared_methods.any? { |m| m.name == name && java.lang.reflect.Modifier.isNative(m.modifiers) }
          end
        else
          raise unless Pricing.method(:total).source_location.nil?
          raise unless HgbNative::Batch.method(:total).source_location.nil?
        end
        [[1.5, 2, true], [1, 2, nil], [2**80, 2, false]].each do |args|
          begin
            Pricing.total(*args)
            raise 'bad argument accepted'
          rescue TypeError, RangeError
          end
        end
        raise unless Thread.new { Pricing.total(3, 4, false) }.value == 12
        batch = HgbNative::Batch
        max = 2**63 - 1
        min = -2**63
        rows = [[max, 1, false], [min, 1, false], [max, 2, true], [0, -2, false]].each(&:freeze).freeze
        raise unless batch.total([]) == []
        raise unless batch.minimum([[], []]) == [1, 1]
        # A non-scalar local blocks the enclosing method and a caller whose
        # result and formal parameters would otherwise qualify for batching.
        raise if batch.respond_to?(:labeled) || batch.respond_to?(:zero_cost)
        raise unless Pricing.zero_cost(0) && !Pricing.zero_cost(1)
        raise unless Thread.new { batch.total(rows) }.value == [max, min, 0, 0]
        raise unless batch.complimentary(rows) == [false, false, true, true]
        timed, conversion, native_ns = HgbNative::BatchTiming.total(rows)
        raise unless timed == [max, min, 0, 0] && conversion >= 0 && native_ns >= 0
        [nil, [nil], [[1.0, 1, false]], [[1, '1', true]], [[1, 1, nil]], [[1, 2, 0]]].each do |bad|
          expect_error(TypeError) { batch.total(bad) }
        end
        expect_error(ArgumentError) { batch.total([[1, 2]]) }
        expect_error(ArgumentError) { batch.total([[1, 2, true, 0]]) }
        [min - 1, max + 1].each { |value| expect_error(RangeError) { batch.total([[value, 1, false]]) } }
        trap = RUBY_ENGINE == 'jruby' ? Java::JavaLang::ArithmeticException : RuntimeError
        scalar_error = expect_error(trap) { Pricing.total(max, 2, false) }
        bad = [[1, 1, false], [max, 2, false], [nil, 3, false]]
        batch_error = expect_error(trap) { batch.total(bad) }
        raise unless batch_error.message == scalar_error.message
        expect_error(TypeError) { batch.total(bad.reverse) }
        raise unless batch.total([[2, 3, false]]) == [6]
      end
      ActiveRecord::Base.connection.create_table(:orders, force: true) do |t|
        t.integer :price, :quantity
        t.boolean :waived
      end
      session = ActionDispatch::Integration::Session.new(Rails.application)
      [[125, 3, false], [150, 2, true]].each do |price, quantity, waived|
        row = Order.create!(price:, quantity:, waived:)
        session.get("/orders/#{row.id}")
        raise session.response.body unless session.response.status == 200
        puts session.response.body
      end
      extras = Array.new(1022) { |i| { price: i - 42, quantity: i % 9, waived: i.even? } }
      Order.insert_all!(extras)
      totals = [[125, 3, false], [150, 2, true], *extras.map(&:values)].map { |p, q, w| w ? 0 : p * q }
      [1, 8, 64, 1024].each do |count|
        expected = totals.first(count).to_json
        (native ? %w[scalar batch] : %w[ruby]).each do |dispatch|
          session.get("/orders?count=#{count}&dispatch=#{dispatch}")
          raise session.response.body unless session.response.status == 200 && session.response.body == expected
        end
      end
    RUBY
    request_args = [RUBY_ENGINE, 'café 𐐷']
    reference = run(RUBY, 'bin/rails', 'runner', 'request.rb', 'ruby', *request_args)
    raise reference unless reference.lines.map(&:strip) == ['{"total":375,"free":false}', '{"total":0,"free":true}']
    run(*HOST_COMMAND, '--native', service, '-o', host)
    initialized = run(host)
    raise initialized unless initialized.include?(JVM ? 'embedded JRuby' : 'embedded CRuby')
    puts initialized
    output = run(host, 'runner', 'request.rb', 'native', *request_args)
    raise output unless output == reference
    puts output
    raise unless run(*HOST_COMMAND, '--', 'runner', 'request.rb', 'ruby', *request_args) == reference
    _, err, status = Open3.capture3(*HOST_COMMAND, '--', 'runner', '-', stdin_data: "warn 'from stdin'; exit 17\n")
    raise err unless status.exitstatus == 17 && err.include?('from stdin')
    File.open(service, 'a') { |f| f.puts '# source changed' }
    run(host, failure: 'native source changed')
    File.write(service, "class Pricing\n  #: (Integer) -> bool\n  def self.total(x)\n    x + 1\n  end\nend\n")
    run(*HOST_COMMAND, '--native', service, failure: 'incompatible types')
    run(HGB, 'rails', tmp, '--runtime', JVM ? 'jruby' : 'cruby', failure: 'missing')
    puts "Rails boot, scalar and batched database-backed requests matched #{RUBY_ENGINE}"
  end
end
