# frozen_string_literal: true

require 'tmpdir'
require_relative '../../lib/hgb'

binary = File.expand_path(ARGV.fetch(0))
frontend = ENV.fetch('HGB_RAILS_FRONTEND') { File.join(__dir__, '../../host/rails/extract.rb') }
ENV['HGB_RAILS_FRONTEND'] = File.expand_path(frontend)

Dir.mktmpdir('hgb-ruby') do |dir|
  root = File.join(dir, 'project with spaces')
  Dir.mkdir(root)
  config = File.join(root, '.hgb.yml')
  src = 'lib; touch EXECUTED'
  Dir.mkdir(File.join(root, src))
  file = File.join(root, src, 'unit price.rb')
  File.write(file, "if 2 * 3 < 7\n  puts 21\nelse\n  puts 0\nend\n")
  result = Hgb.audit(file, binary: binary)
  raise result.inspect unless result.success? && result.report.values_at('checked', 'excluded') == [1, 1]
  raise result.stdout unless result.report.fetch('results').first.fetch('file') == file

  # Run the actual Rake CLI in a separate process: the parent test runner
  # disables gem activation, and SystemExit must propagate to the caller.
  File.write(File.join(dir, 'Rakefile'), <<~'RUBY')
    require 'hgb/rake_task'
    task(:environment) { raise 'task booted the app' }
    Hgb::RakeTask.new(:review, config: 'project with spaces/.hgb.yml', binary: ENV.fetch('HGB_BIN'))
  RUBY
  rake = lambda do |expected|
    clean = { 'HGB_BIN' => binary, 'RAKEOPT' => nil, 'RUBYOPT' => nil }
    out, err, status = Open3.capture3(clean, RbConfig.ruby, '-I', File.expand_path('../../lib', __dir__),
                                      '-rrake', '-e', 'Rake.application.run', '--', 'review', chdir: dir)
    raise "rake exited #{status.exitstatus}: #{out}\n#{err}" unless status.exitstatus == expected
    [out, err]
  end

  File.write(config, "path: #{src}\n")
  result = Hgb.project(config: config, binary: binary)
  raise result.inspect unless result.success? && result.report.fetch('results').first.fetch('file') == "#{src}/unit price.rb"
  raise 'Rake changed output' unless rake.call(0) == [result.stdout, result.stderr]
  sarif = Hgb.audit(file, format: :sarif, binary: binary)
  raise sarif.inspect unless sarif.success? && sarif.report.fetch('runs').first.fetch('results').any?

  File.write(file, "def broken(\n")
  result = Hgb.project(config: config, binary: binary)
  raise result.inspect unless result.exitstatus == 1 && result.report.fetch('rejected') == 1
  raise 'Rake lost rejection' unless rake.call(1) == [result.stdout, result.stderr]
  File.unlink(file)
  result = Hgb.project(config: config, binary: binary)
  raise result.inspect unless result.exitstatus == 2
  raise 'Rake lost incomplete check' unless rake.call(2) == [result.stdout, result.stderr]

  marker = File.join(root, 'EXECUTED')
  File.write(file, <<~RUBY)
    File.write(#{marker.inspect}, 'bad')
    def bump(row)
      row.update(total: row.total + 1)
    end
  RUBY
  result = Hgb.flow(file, binary: binary)
  raise result.inspect unless result.success? && result.report.fetch('writes').first.fetch('verdict') == 'REVIEW'
  File.write(config, "mode: flow\npath: #{src}\n")
  write = JSON.parse(rake.call(0).first).fetch('writes').first
  raise write.inspect unless write.values_at('method', 'verdict') == %w[bump REVIEW]

  Dir.mkdir(File.join(root, 'queue registry'))
  File.write(File.join(root, 'queue registry', 'jobs.yml'), "queues: [billing]\n")
  File.write(file, <<~RUBY)
    File.write(#{marker.inspect}, 'bad')
    class Charge < Service::Job
      queue_as :billing
      include Iteration
      def build_enumerator(id, cursor:); end
      def each_iteration(item, id); end
    end
    Charge.perform_later(42)
  RUBY
  File.write(config, <<~YAML)
    mode: workers
    worker_bases: [Other::Job, Service::Job]
    queues: queue registry
    iteration_module: Iteration
  YAML
  result = Hgb.project(config: config, binary: binary)
  raise result.inspect unless result.success? && result.report.values_at('checked', 'queues') == [1, 1]
  File.write(File.join(root, 'queue registry', 'jobs.yml'), "queues: [low]\n")
  failure = Hgb.workers(root, worker_bases: ['Service::Job'], queues: 'queue registry',
                        iteration_module: 'Iteration', format: :text, binary: binary)
  raise failure.inspect unless failure.exitstatus == 1 && failure.stdout.include?("queue 'billing'")

  ['unknown: true', 'binary: ./app', 'path: --help', 'path: ../other', 'path: false', 'path: [src]',
   'path: !ruby/object:Object {}', 'path: !custom src', 'mode: run', 'queues: jobs',
   "mode: workers\nworker_bases: Job", "mode: workers\niteration_module: --help", "mode: flow\nformat: sarif",
   "path: &a lib\nformat: *a", "path: lib\npath: .", "path: lib\n---\npath: .", 'path: [',
   %q{path: "<%= File.write('EXECUTED', 'bad') %>"}].each do |body|
    File.write(config, body)
    begin
      Hgb.project(config: config, binary: binary)
      raise "accepted invalid configuration: #{body}"
    rescue Hgb::ConfigError
      # Invalid project data is not a native analysis result.
    end
  end
  out, err = rake.call(2)
  raise err unless out.empty? && err.include?('.hgb.yml')
  raise 'evaluated project input' if File.exist?(marker)
end
puts 'Ruby API, project configuration and Rake checks passed'
