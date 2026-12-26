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
      end
    RUBY
    File.write('app/models/order.rb', "class Order < ApplicationRecord\nend\n")
    File.write('app/controllers/orders_controller.rb', <<~'RUBY')
      class OrdersController < ApplicationController
        def show
          order = Order.find(params[:id])
          total = Pricing.total(order.price, order.quantity, order.waived)
          render json: { total: total, free: Pricing.free(total) }
        end
      end
    RUBY
    File.write('config/routes.rb', <<~'RUBY')
      Rails.application.routes.draw do
        resources :orders, only: :show
      end
    RUBY
    File.write('request.rb', <<~'RUBY')
      raise unless Rails.application.initialized? && Rails.env.test?
      native = ARGV.fetch(0) == 'native'
      raise 'wrong runtime' unless RUBY_ENGINE == ARGV.fetch(1)
      raise 'argument encoding changed' unless ARGV.fetch(2) == 'café 𐐷'
      if native
        raise unless Pricing.method(:total).owner == HgbNative
        if RUBY_ENGINE == 'jruby'
          bridge = Java::Hgb::Bridge.java_class
          raise unless bridge.declared_methods.any? { |m| m.name == 'n0' && java.lang.reflect.Modifier.isNative(m.modifiers) }
        else
          raise unless Pricing.method(:total).source_location.nil?
        end
        [[1.5, 2, true], [1, 2, nil], [2**80, 2, false]].each do |args|
          begin
            Pricing.total(*args)
            raise 'bad argument accepted'
          rescue TypeError, RangeError
          end
        end
        raise unless Thread.new { Pricing.total(3, 4, false) }.value == 12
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
    puts "Rails boot, native dispatch and database-backed requests matched #{RUBY_ENGINE}"
  end
end
