# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

# Only this fixture runs. The hook contract is ordered sends on one instance.
module Interactor
  class Stop < StandardError; end
  class Context
    def fail!(message:) = raise Stop, message
  end

  def context = (@context ||= Context.new)
  def invoke
    self.class.hooks.each { |name| send(name) }
    call
  rescue Stop
    :stopped
  rescue NoMethodError => e
    raise unless e.receiver.nil?
    e.name
  end
end

class Dispatcher
  def self.hooks = (@hooks ||= [])
  def self.before(name) = hooks << name
  def rows = []
end

Dir.mktmpdir('hgb-hooks') do |root|
  hgb = File.expand_path(ARGV.fetch(0))
  source = <<~'RUBY'
    Task = Interactor.dup
    module Batch
      module Preparation
        def prepare = inspect_row
      end
      module Reporting
        def report(error, message: error.message, stop: true, fatal: false, &block)
          return if !stop
          context.fail!(message: message)
        end
      end
      class Reader < Dispatcher
        include Task
        include Reporting
        include Preparation
        def warmup = prepare
        before :validate
        before :inspect_row
        def chosen = rows.find { |r| r == :a } || rows.find { |r| r == :b }
        def active = rows.select { |r| r != :ignored }
        def validate
          list = active
          raise ArgumentError if list.empty?
        rescue ArgumentError => e
          report(e, fatal: true)
        end
        def inspect_row = chosen.code
        def call = display
        def display = chosen.title
      end
    end
  RUBY
  {
    source => :stopped,
    source.sub('before :validate', "before :warmup\n    before :validate") => :code,
    source.sub('fatal: true', 'stop: false') => :code,
    source.sub('stop: true', 'stop: false') => :code,
    source.gsub(/before :(validate|inspect_row)/) { $1 == 'validate' ? 'before :inspect_row' : 'before :validate' } => :code
  }.each do |code, outcome|
    path = File.join(root, 'reader.rb')
    File.write(path, code)
    env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/no/prism', 'HGB_RAILS_RUBY' => '/no/ruby' }
    out, err, status = Open3.capture3(env, hgb, 'verify', root, '--bugs', '--runtime', 'blood', '--json')
    raise err unless status.success?
    findings = JSON.parse(out).fetch('findings').select { |f| f['kind'] == 'nil-return' }.to_h { |f| [f['method'], f] }
    expected = outcome == :stopped ? 'PROVED' : 'REVIEW'
    raise findings.inspect unless findings.fetch('inspect_row')['verdict'] == expected
    if outcome == :stopped
      raise findings.inspect unless findings.fetch('display')['verdict'] == 'PROVED'
    end
    sandbox = Module.new
    sandbox.module_eval(code, path)
    reader = sandbox.const_get(:Batch)::Reader
    raise code unless reader.new.invoke == outcome
    # A nonempty selection does not guarantee a find hit.
    reader.define_method(:rows) { [:other] }
    raise code unless reader.new.invoke == :code
  end
end
