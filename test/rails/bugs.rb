# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-bugs') do |root|
  file = File.join(root, 'math.rb')
  old = File.join(root, 'old.rb')
  run = lambda do |mode, *opts, status: 0|
    # Replay traces contain UTF-8 arrows even on hosts with the C locale.
    json, err, result = Open3.capture3({ 'LC_ALL' => 'C' }, ARGV.fetch(0), mode, file, '--bugs', '--json', *opts)
    raise "#{err}\n#{json}" unless result.exitstatus == status
    JSON.parse(json) unless json.empty?
  end
  File.write(old, "def ratio(x)\n  8 / 4\nend\n")
  File.write(file, "def ratio(x)\n  8 / 0\nend\n")
  %w[verify --proof].each do |mode|
    static = run.call(mode, '--against', old)
    finding = static.fetch('findings').find { |f| f['replay'] == 'division' }
    raise static.inspect unless finding && finding.values_at('revision', 'evidence', 'inputs') == ['added', '', [8, 0]]
    replay = run.call(mode, '--against', old, '--replay')
    raise replay.inspect unless replay['findings'].any? { |f| f['verdict'] == 'REPRODUCED' && f['evidence'].include?('ZeroDivisionError') }
  end
  File.write(old, "\n\n#{File.read(file)}")
  same = run.call('verify', '--against', old)
  raise same.inspect unless same['findings'].map { |f| f['revision'] } == ['unchanged']
  File.write(file, "def ratio(x)\n  8 / 4\nend\n")
  removed = run.call('verify', '--against', old, '--replay')
  raise removed.inspect unless removed['findings'].map { |f| f.values_at('revision', 'verdict') } == [%w[removed REPRODUCED]]
  File.write(old, "def ratio(x)\n  return 0 if x <= 3\n  8 / (x - 3)\nend\n")
  File.write(file, "def ratio(x)\n  return 0 if x < 3\n  8 / (x - 3)\nend\n")
  delta = run.call('verify', '--against', old, '--replay')
  witness = delta['findings'].find { |f| f['kind'] == 'new-failure-path' }
  raise delta.inspect unless witness && witness.values_at('inputs', 'verdict') == [[3], 'REPRODUCED']
  raise delta.inspect unless witness['evidence'].include?('returned before')
  File.write(old, "def bad(\n")
  invalid = run.call('verify', '--against', old, status: 2)
  raise invalid.inspect unless invalid['issues'].any? { |s| s.include?('comparison incomplete') }
  run.call('verify', '--html', status: 2)
  run.call('verify', '--against', status: 2)
  run.call('--proof', '--replay', '--replay', status: 2)

  File.write(file, <<~'RUBY')
    raise 'must not load this file'
    class Batch
      def reduce(rows)
        rows.uniq { |row| row[1]['asset'] }.group_by { |owner, _| owner }
      end
      def bump(record)
        Order.transaction { record.update!(count: record.count + 1) }
      end
      def locked(record)
        Order.transaction do
          record.lock!
          record.update!(count: record.count + 1)
        end
      end
      def label(text)
        text.split('/').last.delete('@')
      end
      def network
        send_invoice!
        8 / 0
      end
    end
  RUBY
  static = run.call('verify').fetch('findings').to_h { |f| [f['kind'], f] }
  group = static.fetch('partition')
  raise group.inspect unless group.values_at('verdict', 'inputs', 'replay') == ['COUNTEREXAMPLE', [0, 1, 2], 'partition']
  snapshot = static.fetch('write-snapshot')
  raise snapshot.inspect unless snapshot.values_at('verdict', 'inputs', 'replay') == ['COUNTEREXAMPLE', [0, 1, 1], 'snapshot']
  replay = run.call('verify', '--replay')
  findings = replay.fetch('findings')
  group = findings.find { |f| f['kind'] == 'partition' }
  raise replay.inspect unless group && group.values_at('scope', 'method', 'verdict') == %w[Batch reduce REPRODUCED]
  raise replay.inspect unless findings.select { |f| f['kind'] == 'write-snapshot' }.map { |f| f['method'] } == ['bump']
  raise replay.inspect unless findings.any? { |f| f['method'] == 'label' && f['evidence'].include?('NoMethodError') && f['verdict'] == 'REPRODUCED' }
  raise replay.inspect if findings.any? { |f| f['method'] == 'network' && f['verdict'] == 'REPRODUCED' }
  raise replay.inspect unless findings.any? { |f| f['method'] == 'bump' && f['verdict'] == 'COUNTEREXAMPLE' && f['evidence'].include?('reduced model only') }

  File.write(file, <<~'RUBY')
    class Templates
      def interpolation
        "#{count = 0} #{11 / count}"
      end
      def memo
        @value ||= 12 / 0
      end
      def arguments(items, **options, &block)
        send_all(*items, **options, &block)
        items.map(&:name)
        yield(13 / 0)
      end
      def block_conversion(items)
        items.map(&build(14 / 0))
      end
      def spread
        send_all(*build(15 / 0))
      end
      def keywords
        send_all(**build(16 / 0))
      end
      def parent
        super(17 / 0)
      end
      def forwarded(...)
        super
        delegate(...)
      end
      def dispatch
        count = -1
        case (count += 1)
        when :a, :b then :first
        when :c then :second
        else :other
        end
        18 / count
      end
      def swapped
        left, right = 0, 1
        left, right = right, left
        19 / right
      end
      def update(table)
        i = -1
        table[i += 1] ||= {}
        20 / i
      end
      def conditional
        case
        when true, 99 / 0 then 21 / 0
        else 98 / 0
        end
      end
      def shapes(items)
        previous = 0
        previous, @later = items
        [1, *items][5]
        97 / previous
      end
      def symbols(name)
        /#{name}/i
        :"non-identifier"
        ->(x) { :"#{x}" }
        1.5 / 0
        (1..3)
      end
      def short_circuit
        nil&.field ||= 96 / 0
        true || "#{95 / 0}"
      end
    end

    class Action
      include ::Interactor
      def call
        context.fail!
        94 / 0
      end
      class Other
        def call
          context.fail!
          22 / 0
        end
      end
    end
  RUBY
  expanded = run.call('verify')
  raise expanded.inspect unless expanded.fetch('skipped').empty?
  failures = expanded.fetch('findings').select { |f| f['kind'] == 'zero-divisor' }
  raise expanded.inspect unless failures.map { |f| f['inputs'] }.sort == (11..22).map { |x| [x, 0] }
  raise expanded.inspect if expanded.fetch('findings').any? { |f| f['kind'] == 'out-of-range-index' }

  File.write(file, <<~'RUBY')
    Registry::ROWS = [1, 2]
    class Report
      DEFAULT = 'report'
      def render(row, list)
        @@sink ||= $stdout
        @@sink = nil if defined?(@disabled)
        first, *rest, last = *list
        case row
        in {status: 200..299} then 31 / 0
        in String then 32 / 0
        end
        /(?<prefix>a)/ =~ first
        [prefix, $1, rest, last]
      end
    end
  RUBY
  patterns = run.call('verify')
  raise patterns.inspect unless patterns['skipped'].empty?
  raise patterns.inspect unless patterns['findings'].select { |f| f['kind'] == 'zero-divisor' }.map { |f| f['inputs'] }.sort == [[31, 0], [32, 0]]

  # A cached /o interpolation is not an unconditional evaluation on each invocation.
  File.write(file, <<~'RUBY')
    def once(input)
      /#{input}/o
    end
  RUBY
  partial = run.call('verify')
  raise partial.inspect unless partial.fetch('skipped').any? { |s| s.include?('once: opaque interpolated_regular_expression_node') }
end
