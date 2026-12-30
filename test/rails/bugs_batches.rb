# frozen_string_literal: true

require 'json'
require 'open3'
require 'rbconfig'
require 'tmpdir'

Dir.mktmpdir('hgb-batch-witness') do |dir|
  exe = File.expand_path(ARGV.fetch(0))
  env = { 'PATH' => '', 'HGB_RAILS_RUBY' => '/no/ruby' }
  models = File.join(dir, 'models.rb')
  caller = File.join(dir, 'controller.rb')
  source = <<~'RUBY'
    class Issue
      def self.move(ids)
        transaction do
          ids.each_with_index do |id, n|
            where(id: id).update_all(position: n)
          end
        end
      end
      class << self
        def authors
          windows(last: latest, step: 4) do |start, stop|
            Issue.select(:author_id).distinct.where('id BETWEEN ? AND ?', start, stop).count
          end
        end
        def windows(last:, step: 1_000)
          last = last.to_i
          (0...last).step(step).sum do |first|
            yield(first, first + step)
          end
        end
      end
    end
  RUBY
  controller = <<~'RUBY'
    class IssuesController
      def reorder(values)
        ids = values.map(&:to_i)
        result = Issue.move(ids)
        render_as do |format|
          if result&.any?
            success
          else
            failure
          end
        end
      end
    end
  RUBY
  File.write(models, source)
  File.write(caller, controller)
  scan = lambda do
    out, err, status = Open3.capture3(env, exe, 'verify', dir, '--bugs', '--runtime', 'blood', '--json')
    raise "#{out} #{err}" unless status.success?
    JSON.parse(out).fetch('findings').select { |f| f['kind'].start_with?('batch-') }
  end
  report = scan.call
  raise report.inspect unless report.map { |f| f['kind'] }.sort == %w[batch-distinct batch-overlap batch-result]
  update = report.find { |f| f['kind'] == 'batch-result' }
  raise update.inspect unless update['file'] == 'controller.rb' && update['trace'].join.include?('models.rb:L5')
  overlap = report.find { |f| f['kind'] == 'batch-overlap' }
  raise overlap.inspect unless overlap['inputs'] == [0, 4, 8]
  File.write(caller, controller.sub('|format|', '|result|'))
  raise 'shadowed result' if scan.call.any? { |f| f['kind'] == 'batch-result' }
  File.write(caller, controller)
  File.write(models, source.sub('each_with_index', 'map').sub('first + step', 'first + step - 1').sub(':author_id', ':id'))
  raise 'safe variant still flagged' unless scan.call.empty?

  # Execute only a reduction of the witness, not the Rails file. Compare
  # against actual Enumerable return values and Range#cover? in CRuby.
  lo, mid, hi = overlap['inputs']
  id, affected = update['inputs']
  reference = <<~RUBY
    puts [(#{lo}..#{mid}), (#{mid}..#{hi})].count { |window| window.cover?(#{mid}) }
    puts [#{id}].each_with_index { |_, _| #{affected} }.any?
  RUBY
  expected, err, status = Open3.capture3(RbConfig.ruby, '--disable-gems', '-e', reference)
  raise err unless status.success? && expected == "2\ntrue\n"
  entry = File.join(dir, 'witness.rb')
  File.write(entry, <<~RUBY)
    hits = 0
    row = #{mid}
    if row >= #{lo} && row <= #{mid}
      hits += 1
    end
    if row >= #{mid} && row <= #{hi}
      hits += 1
    end
    puts hits
    puts [#{id}].any?
  RUBY
  out, err, status = Open3.capture3(env, exe, 'run', entry, '--runtime', 'blood')
  raise "#{out} #{err}" unless status.success? && out == expected
end
