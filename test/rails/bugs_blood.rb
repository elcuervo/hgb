# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-blood-bugs') do |root|
  exe = File.expand_path(ARGV.fetch(0))
  env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => root, 'HGB_RAILS_RUBY' => File.join(root, 'no-ruby') }
  run = lambda do |path, *opts, status: 0|
    output, err, result = Open3.capture3(env, exe, 'verify', path, '--bugs', '--runtime', 'blood', *opts, chdir: root)
    raise "#{result}: #{err}\n#{output}" unless result.exitstatus == status
    opts.include?('--json') ? JSON.parse(output) : output
  end
  dir = File.join(root, 'app')
  Dir.mkdir(dir)
  File.write(File.join(root, 'ignored.rb'), "def ignored(s); s.split.first.strip; end\n")
  file = File.join(dir, 'jobs.rb')
  source = <<~'RUBY'
    raise 'static only'
    module Shop
      class Batch < Worker
        def level(value)
          return 'low' if value <= 20
          return 'medium' if value <= 70
          'high' if value > 70
        end
        def count(rows)
          rows
            .uniq { |row| row[1]['item'] }
            .group_by { |id, _| id }
            .map { |id, items| [id, items.size] }
        end
        def bump(row)
          row.update!(count: row.count + 1)
        end
        def reorder
          rows = Entry.all
          return unless rows.size == @ids.length
          Entry.transaction do
            @ids.each.with_index(1) do |id, index|
              item = rows.detect { |row| row.id == id }
              next if item.position == index
              item.position = index
            end
          end
        end
        def label(input)
          input = input.split('/').last
          input if input.match?(FORMAT)
        end
        def register
          customer = find_record || create_record
          account.update!(owner: customer.id)
        rescue StandardError => e
          report(e)
        end
        def find_record
          users = Directory.search(query: query).to_a
          raise TooMany, 'multiple' if users.many?
        rescue TooMany => e
          warn(e)
        ensure
          return users&.first.presence
        end
        def create_record
          Directory.create(name: account.name)
        end
      end
      class Delivery
        class << self
          def run(id)
            item = reserve(id)
            return unless item
            begin
              result = send_order(id)
              if result.failed?
                raise Retry
              else
                item.update!(status: :done, finished_at: Time.current, held_at: nil)
              end
            rescue StandardError => e
              item.update!(status: :pending, held_at: nil, error: e.message)
              raise
            end
          end
          def reserve(id)
            row = Order.find_by(id: id)
            row.with_lock do
              raise Busy if row.active? && row.held_at && row.held_at > LIMIT.ago
              row.update!(status: :working, held_at: Time.current)
            end
            row
          rescue Busy
            nil
          end
        end
      end
    end
  RUBY
  File.write(file, source)
  result = run.call(root, '--json')
  raise result.inspect unless result['files'] == 1 && result['skipped'].empty? && result['issues'].empty?
  findings = result.fetch('findings')
  expected = {
    'unreachable-guard' => ['level', 'PROVED'], 'partition' => ['count', 'COUNTEREXAMPLE'],
    'collection-membership' => ['reorder', 'COUNTEREXAMPLE'], 'collection-duplicates' => ['reorder', 'COUNTEREXAMPLE'],
    'empty-split' => ['label', 'COUNTEREXAMPLE'], 'masked-fallback' => ['register', 'COUNTEREXAMPLE'],
    'write-lease' => ['self.run', 'COUNTEREXAMPLE'], 'write-snapshot' => ['bump', 'COUNTEREXAMPLE']
  }
  expected.each do |kind, match|
    found = findings.select { |f| f['kind'] == kind }
    raise "#{kind}: #{result}" unless found.one? && found.first.values_at('method', 'verdict') == match
    scope = kind == 'write-lease' ? 'Shop::Delivery' : 'Shop::Batch'
    raise found.inspect unless found.first.values_at('file', 'scope') == ['jobs.rb', scope]
  end
  lease = findings.find { |f| f['kind'] == 'write-lease' }
  raise lease.inspect unless lease['trace'].last.include?('over B') && source.lines[lease['line'] - 1].include?('status: :pending')
  raise lease.inspect unless lease['inputs'] == [0, 1, 1] && lease['evidence'].include?('claim time > cutoff')
  snapshot = findings.find { |f| f['kind'] == 'write-snapshot' }
  raise snapshot.inspect unless snapshot['inputs'] == [0, 1, 1] && snapshot['evidence'].include?('ends at 1, not 2')
  partition = findings.find { |f| f['kind'] == 'partition' }
  raise partition.inspect unless partition['inputs'] == [0, 1, 2] && partition['evidence'].include?('[1, 2] become [1]')
  raise findings.inspect unless findings.find { |f| f['kind'] == 'collection-duplicates' }['inputs'] == [2, 1, 1]
  fixed = File.join(root, 'revised.rb')
  File.write(fixed, source.sub("'high' if value > 70", "'high'")
                          .sub("row[1]['item']", "[row[0], row[1]['item']]")
                          .sub('row.update!(count: row.count + 1)', 'row.with_lock { row.update!(count: row.count + 1) }')
                          .sub('rows.size == @ids.length', 'rows.map(&:id).sort == @ids.sort')
                          .sub('input.match?', 'input&.match?')
                          .sub('ensure', 'else')
                          .sub('item.update!(status: :pending', 'Order.where(id: id, owner: token).update_all(status: :pending'))
  diff = run.call(fixed, '--json', '--against', file)
  removed = diff.fetch('findings').select { |f| f['revision'] == 'removed' }.map { |f| f['kind'] }
  raise diff.inspect unless (expected.keys - removed).empty?
  raise diff.inspect unless diff['findings'].any? { |f| f.values_at('kind', 'revision', 'verdict') == %w[partition added PROVED] }
  raise unless run.call(file).include?('Shop::Batch#count') && run.call(file, '--html').include?('masked-fallback')
  # Compare the projected guards and arithmetic witnesses with CRuby on
  # isolated inputs. The verifier still runs with no Ruby on PATH.
  probe = <<~'RUBY'
    class Probe
      def self.wrap(...) = new.label(...)
      def label(n)
        case n
        when nil, false then return :skip
        else
          return :impossible if n.nil?
          a, b = n, 1
          a, b = b, a
          slots = {}
          slots[:value] = "#{a / b}"
        end
      end
      def pick
        %w[green blue][2]
      end
    end
  RUBY
  File.write(fixed, probe)
  observed = Module.new.module_eval(probe + "\nProbe")
  raise unless [nil, false, 1, 2].map { |n| observed.wrap(n) } == [:skip, :skip, '1', '0']
  raise unless observed.new.pick.nil?
  begin
    observed.wrap(0)
    raise 'expected zero divisor'
  rescue ZeroDivisionError
  end
  measured = run.call(fixed, '--json')
  raise measured.inspect unless measured['skipped'].empty? && measured['issues'].empty? && measured['methods'] == 3
  by_kind = measured.fetch('findings').to_h { |row| [row['kind'], row] }
  raise measured.inspect unless by_kind.fetch('unreachable-guard').values_at('line', 'verdict') == [7, 'PROVED'] &&
                                by_kind.fetch('out-of-range-index').fetch('inputs') == [2, 2]
  File.write(fixed, probe.sub('n, 1', '0, 1'))
  zero = run.call(fixed, '--json').fetch('findings').select { |row| row['kind'] == 'zero-divisor' }
  raise zero.inspect unless zero.one? && zero.first.values_at('line', 'inputs') == [11, [1, 0]]
  File.write(fixed, probe.sub('n, 1', '1, 1').sub('[2]', '[1]'))
  raise unless run.call(fixed, '--json').fetch('findings').map { |row| row['kind'] } == ['unreachable-guard']
  cache_probe = <<~'RUBY'
    class Packet < Hash
      def raw
        @raw ||= fetch(:row) { {} }
      end
      def copy(row)
        return unless row
        row.dup
      end
      def data
        @data ||= copy(raw)
      end
      def nested
        data[:tag] = raw[:tag]
      end
      def tag
        data[:tag] = 1
      end
    end
    class Payload
      def initialize(body)
        @body = body
      end
      def row
        @row ||= begin
          object = JSON.parse(@body)
          object['rows'].first
        end
      end
      def tag
        row['tag']
      end
    end
  RUBY
  File.write(fixed, cache_probe)
  caches = run.call(fixed, '--json').fetch('findings').select { |f| f['kind'] == 'nil-cache' }
  raise caches.inspect unless caches.map { |f| f.values_at('method', 'verdict') } ==
                              [%w[data COUNTEREXAMPLE], %w[row COUNTEREXAMPLE]]
  sandbox = Module.new
  sandbox.module_eval(cache_probe)
  packet = sandbox.const_get(:Packet).new
  packet[:row] = nil
  raise caches.inspect unless caches.first['detail'].include?('tag sends .[]=') && caches.first['evidence'].include?('stored nil')
  { nested: :[], tag: :[]= }.each do |call, operation|
    packet.public_send(call)
    raise "expected nil receiver in #{call}"
  rescue NoMethodError => e
    raise unless e.receiver.nil? && e.name == operation
  end
  packet.delete(:row)
  raise unless packet.tag == 1
  payload = sandbox.const_get(:Payload)
  size, = caches.last.fetch('inputs')
  begin
    payload.new(JSON.generate(rows: Array.new(size) { { tag: 1 } })).tag
    raise 'expected nil receiver after empty response'
  rescue NoMethodError => e
    raise unless e.receiver.nil? && e.name == :[]
  end
  raise unless payload.new(JSON.generate(rows: [{ tag: 1 }])).tag == 1

  guarded = <<~'RUBY'
    class Channel
      attr_reader :params
      def initialize(params)
        @params = params
      end
      def deliver
        if member
          return :ready if allowed?
        end
        :skip
      end
      private
      def allowed?
        member.active? && params[:mode] == :on
      end
      def member
        @member ||= case params[:mode]
                    when :on then params[:member]
                    else nil
                    end
      end
    end
    module Store
      def fetch(key)
        yield
      end
    end
    class Envelope
      include Store
      def raw
        @raw ||= fetch(:row) { {} }
      end
      def copy(row)
        return unless row
        row.dup
      end
      def data
        @data ||= copy(raw)
      end
      def tag
        data[:tag] = 1
      end
    end
  RUBY
  File.write(fixed, guarded)
  grouped = run.call(fixed, '--json').fetch('findings').select { |f| f['kind'] == 'nil-cache' }
  raise grouped.inspect unless grouped.map { |f| f.values_at('method', 'verdict') }.sort == [%w[data REVIEW], %w[member PROVED]]
  member = grouped.find { |f| f['method'] == 'member' }
  raise member.inspect unless member['proof_scope'] == 'guarded-entries' && member['trace'].last.include?('guarded calls')
  sandbox.module_eval(guarded)
  channel = sandbox.const_get(:Channel).new({})
  raise unless channel.deliver == :skip && sandbox.const_get(:Envelope).new.tag == 1
  begin
    channel.send(:allowed?)
    raise 'expected a direct call to bypass the guard'
  rescue NoMethodError => e
    raise unless e.receiver.nil? && e.name == :active?
  end

  run.call(file, '--replay', status: 2)
  run.call(File.join(root, 'absent.rb'), '--json', status: 2)
  File.write(fixed, "def missing(\n")
  broken = run.call(fixed, '--json', status: 2)
  raise broken.inspect unless broken['issues'].any? { |s| s.include?('revised.rb:1') } && broken['findings'].empty?
end
