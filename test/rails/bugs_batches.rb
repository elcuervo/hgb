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
          Record.role(:reading) do
            windows(last: ::Issue.last&.id, step: 4) do |start, stop|
              Issue.select(:author_id).distinct.where('id BETWEEN ? AND ?', start, stop).count
            end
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
  scan = lambda do |prefix = 'batch-'|
    out, err, status = Open3.capture3(env, exe, 'verify', dir, '--bugs', '--runtime', 'blood', '--json')
    raise "#{out} #{err}" unless status.success?
    JSON.parse(out).fetch('findings').select { |f| f['kind'].start_with?(prefix) }
  end
  report = scan.call
  raise report.inspect unless report.map { |f| f['kind'] }.sort == %w[batch-distinct batch-overlap batch-result]
  raise report.inspect unless report.all? { |f| f['verdict'] == 'COUNTEREXAMPLE' && f['evidence'].include?('no database queried') }
  update = report.find { |f| f['kind'] == 'batch-result' }
  raise update.inspect unless update['file'] == 'controller.rb' && update['trace'].join.include?('models.rb:L5')
  overlap = report.find { |f| f['kind'] == 'batch-overlap' }
  raise overlap.inspect unless overlap['inputs'] == [0, 4, 8]
  distinct = report.find { |f| f['kind'] == 'batch-distinct' }
  raise distinct.inspect unless distinct['inputs'] == [1, 5]
  raise update.inspect unless update['inputs'] == [0, 0] && update['trace'].join.include?('table IDs [1]')
  File.write(models, source.sub('::Issue.last&.id', 'latest'))
  unknown = scan.call.reject { |f| f['kind'] == 'batch-result' }
  raise unknown.inspect unless unknown.size == 2 && unknown.all? { |f| f['verdict'] == 'REVIEW' }
  File.write(models, source.sub('::Issue.last&.id', '4'))
  raise 'exclusive limit admits only one batch' unless scan.call.map { |f| f['kind'] } == ['batch-result']
  File.write(models, source)
  File.write(caller, controller.sub('|format|', '|result|'))
  raise 'shadowed result' if scan.call.any? { |f| f['kind'] == 'batch-result' }
  File.write(caller, controller)
  disjoint = source.sub('first + step', 'first + step - 1').sub(':author_id', ':id')
  File.write(models, disjoint)
  gap = scan.call.find { |f| f['kind'] == 'batch-gap' }
  raise gap.inspect unless gap && gap['verdict'] == 'COUNTEREXAMPLE'
  start, stop, final_id = gap['inputs']
  covered = (start...final_id).step(4).count { |n| (n..n + 3).cover?(final_id) }
  raise gap.inspect unless covered.zero? && stop == final_id - 1
  fixed = disjoint.sub('0...last', '0..last').sub('each_with_index do |id, n|', 'map do |id|').sub('position: n', 'position: 1')
  File.write(models, fixed)
  mapped = scan.call
  raise mapped.inspect unless mapped.one? && mapped.first['kind'] == 'batch-result' && mapped.first['trace'].join.include?('map collects')
  mapped_id, mapped_count = mapped.first['inputs']
  raise mapped.inspect unless [mapped_id].map { |key| [1].count(key) } == [mapped_count]
  File.write(models, fixed.sub('update_all(position: 1)', 'update_all(position: 1) > 0'))
  raise 'safe variant still flagged' unless scan.call.empty?

  projection = <<~'RUBY'
    def counts(rows)
      rows.uniq { |r| r[1][:code] }.group_by { |key, _| key }.map { |key, items| [key, items.size] }
    end
  RUBY
  File.write(models, projection + <<~'RUBY')
    def apply(rows)
      counts(rows).each do |key, n|
        row = Item.find(key)
        row.update(total: row.total + n)
      end
    end
  RUBY
  findings = scan.call('').to_h { |f| [f['kind'], f] }
  collision = findings.fetch('partition')
  race = findings.fetch('write-snapshot')
  _, a, b = collision.fetch('inputs')
  initial, delta_a, delta_b = race.fetch('inputs')
  # Only the isolated, pure Enumerable expression runs in CRuby.
  counts = Object.new.instance_eval(projection + "\nmethod(:counts)")
  rows = [[a, { code: 7 }], [b, { code: 7 }]]
  raise collision.inspect unless a != b && counts.call(rows) == [[a, 1]]
  one = counts.call([[a, { code: 7 }]]).to_h.fetch(a)
  two = counts.call([[a, { code: 8 }]]).to_h.fetch(a)
  raise race.inspect unless [one, two] == [delta_a, delta_b]
  stale = initial + two
  serial = initial + one + two
  raise race.inspect unless stale != serial && race['evidence'].include?("ends at #{stale}, not #{serial}")
  File.write(models, projection.sub('r[1][:code]', '[r[0], r[1][:code]]'))
  proof = scan.call('partition').fetch(0)
  raise proof.inspect unless proof['verdict'] == 'PROVED' && proof['inputs'].empty?

  lease_source = <<~'RUBY'
    module Store
      module Loader
        def load_row
          row = Entry.find_by(id: job.id) || Backup.find_by(id: job.id)
          raise Gone unless row
          context.entry = row.is_a?(Backup) ? row.original : row
        rescue Gone => e
          report(e, message: "missing", terminal: true)
        end
      end
      module Reporter
        def report(error, message: error.message, abort_job: true, terminal: false, &block)
          Logger.warn(message)
          return if !abort_job
          context[:final] = terminal
          context.fail!(message: message)
        end
      end
      module Tasks
        class Sync
          include Interactor
          include Store::Loader
          include Store::Reporter
          def call
            if relevant?
              load_row
              persist if changed?
              raise Conflict if mismatch?
            end
          rescue Conflict => e
            report(e)
          end
          def relevant?
            job.keys.intersect?(FIELDS)
          end
          def changed?
            job.code != entry.code
          end
          def mismatch?
            changed? || different_owner?
          end
        end
      end
      class Worker
        ROUTES = {
          'sync' => Tasks::Sync
        }.freeze
        class << self
          def choose(key)
            ROUTES[key] or raise Unknown.new(key), 'no route'
          end
          def clock(key, &block)
            Metrics.time(key, &block)
          end
          def take(job)
            row = Token.find_by(id: job.id)
            row.with_lock do
              raise Busy if row.at > LIMIT.ago
              row.update!(state: :running, at: Time.current)
            end
            row
          end
          def run(job)
            row = take(job)
            begin
              answer = clock(job.kind) do
                choose(job.kind).call(job: job)
              end
              if answer.respond_to?(:failure?) && answer.failure?
                if answer[:final]
                  row.update!(state: :halted, at: nil)
                else
                  row.update!(state: :ready, at: nil)
                  raise Retry
                end
              else
                row.update!(state: :done, finished: Time.current, at: nil)
              end
            rescue Unknown => e
              row.update!(state: :halted, at: nil)
            end
          end
        end
      end
    end
  RUBY
  File.write(models, lease_source)
  leases = scan.call('write-lease')
  proof, races = leases.partition { |f| f['verdict'] == 'PROVED' }
  raise leases.inspect unless proof.one? && proof.first['detail'].include?('Unknown') && races.size == 2
  # Pure CRuby reduction: the same route sees an insert or a correction.
  routes = { 'sync' => lambda do |rows, code|
    row = rows.find { |r| r[:id] == 1 }
    next :halted unless row
    row[:code] != code ? :ready : :done
  end }.freeze
  choose = ->(key) { routes[key] or raise KeyError }
  2.times do
    begin
      choose.call('absent')
      raise 'unexpected dispatch'
    rescue KeyError
      # A fixed miss cannot become a hit when the lease expires.
    end
  end
  races.each do |race|
    raise race.inspect unless race['verdict'] == 'COUNTEREXAMPLE'
    claim, timeout, reclaim, old, code = race.fetch('inputs')
    before = old.zero? ? [] : [{ id: 1, code: old }]
    stale_result = choose.call('sync').call(before, code)
    fresh_result = choose.call('sync').call([{ id: 1, code: code }], code)
    line = lease_source.lines.fetch(race.fetch('line') - 1)
    raise race.inspect unless claim <= reclaim - timeout && fresh_result == :done &&
                              stale_result != :done && line.include?("state: :#{stale_result}")
  end
  File.write(models, lease_source.sub('terminal: true', 'terminal: false'))
  mutated = scan.call('write-lease')
  raise mutated.inspect unless mutated.count { |f| f['verdict'] == 'REVIEW' } == 1 &&
                               mutated.one? { |f| f['inputs'][3] == 1 }
  File.write(models, lease_source.sub('}.freeze', '}'))
  mutable = scan.call('write-lease')
  raise mutable.inspect unless mutable.size == 3 && mutable.all? { |f| f['verdict'] == 'REVIEW' }

  # Execute only a reduction of the witness, not the Rails file. Compare
  # against actual Enumerable return values and Range#cover? in CRuby.
  lo, mid, hi = overlap['inputs']
  id, affected = update['inputs']
  first, last = distinct['inputs']
  [[overlap, { mid => 1, last => 2 }], [distinct, { first => 1, last => 1 }]].each do |finding, rows|
    sum = (lo...rows.keys.last).step(mid - lo).sum do |start|
      rows.select { |key, _| (start..start + mid - lo).cover?(key) }.values.uniq.size
    end
    total = rows.values.uniq.size
    trace = finding['trace'].join
    raise trace unless sum > total && trace.include?("last&.id = #{last}") && trace.include?("sum #{sum} vs global #{total}")
  end
  reference = <<~RUBY
    puts [(#{lo}..#{mid}), (#{mid}..#{hi})].count { |window| window.cover?(#{mid}) }
    ids = ["0"].map(&:to_i)
    raise unless ids == [#{id}]
    puts ids.each_with_index { |key, _| raise unless [1].count(key) == #{affected} }.any?
    puts #{covered}
    puts [#{mapped_id}].map { |key| [1].count(key) }.any?
  RUBY
  expected, err, status = Open3.capture3(RbConfig.ruby, '--disable-gems', '-e', reference)
  raise err unless status.success? && expected == "2\ntrue\n0\ntrue\n"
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
    hits = 0
    if #{final_id} >= #{start} && #{final_id} <= #{stop}
      hits += 1
    end
    puts hits
    puts [#{mapped_count}].any?
  RUBY
  out, err, status = Open3.capture3(env, exe, 'run', entry, '--runtime', 'blood')
  raise "#{out} #{err}" unless status.success? && out == expected
end
