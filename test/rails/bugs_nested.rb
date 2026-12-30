# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-nested') do |root|
  file = File.join(root, 'factory.rb')
  source = <<~'RUBY'
    Widget = Class.new do
      class << self
        def make = new
      end
      def price = 6 / 0
      define_method(:fee) { 8 / 0 }
    end
    def self.build
      Module.new do
        module_function
        def total = 10 / 0
      end
    end
  RUBY
  File.write(file, source)
  env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/no/prism', 'HGB_RAILS_RUBY' => '/no/ruby' }
  out, err, status = Open3.capture3(env, File.expand_path(ARGV.fetch(0)), 'verify', file, '--bugs', '--runtime', 'blood', '--json')
  raise err unless status.success?
  report = JSON.parse(out)
  raise report.inspect unless report.fetch('issues').empty? && report.fetch('skipped').empty? && report.fetch('methods') == 5

  # Constructing the factories must not execute either a method or the registered callback.
  sandbox = Module.new
  sandbox.module_eval(source, file, 1)
  widget = sandbox.const_get(:Widget).make
  targets = { 'price' => widget.method(:price), '<main>' => widget.method(:fee), 'total' => sandbox.build.method(:total) }
  rows = report.fetch('findings').select { |row| row.fetch('kind') == 'zero-divisor' }
  raise rows.inspect unless rows.map { |row| row.fetch('method') }.sort == targets.keys.sort
  rows.each do |row|
    targets.fetch(row.fetch('method')).call
    raise "expected division by zero at #{row.fetch('line')}"
  rescue ZeroDivisionError => e
    site = e.backtrace_locations.find { |frame| frame.path == file }
    raise row.inspect unless site&.lineno == row.fetch('line') && row.fetch('verdict') == 'COUNTEREXAMPLE'
  end
end
