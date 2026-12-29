# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-flow') do |root|
  Dir.mkdir("#{root}/app")
  file = "#{root}/app/worker.rb"
  File.write(file, <<~'RUBY')
    raise 'must not run the app'
    def guarded(id)
      asset = Asset.find_by(id: id)
      return if asset.nil? || asset.removed?
      ship(asset)
      asset&.publish
    end
    def changed(id)
      asset = Asset.find_by(id: id)
      return unless asset
      asset = Asset.find_by(id: other) if refresh?
      asset.publish
    end
    def diverge(x)
      return unless x&.visible? && x.valid?
      save(x)
      notify(x) if x.nil?
    end
    def captured(x)
      return unless x
      list.each { x = nil }
      x.publish
    end
    def batch(ids)
      ids.each do |id|
        Subscription.find(id)
        User.find_by(id: id)
        Feature.find(42)
        wrap { |id| Other.find(id) }
      end
    end
    def nullable(x)
      return if x && check(x)
      x&.publish
    end
    def false_value(x)
      x = false
      x&.to_s
    end
    def mixed(x)
      return unless x
      save(x, x = nil)
    end
    def chain(id)
      record = Model.find_by(id: id)
      return record.owner if record&.owner&.active?
    end
    def conditional_write(x, flag)
      flag ||= (x = 1)
      x&.publish
    end
  RUBY
  run = lambda do |status, *args|
    out, err, result = Open3.capture3(ARGV.fetch(0), 'verify', root, '--flow', *args)
    raise "#{out}\n#{err}" unless result.exitstatus == status
    out
  end
  report = JSON.parse(run.call(0, '--json'))
  proofs = report['proved'].map { |f| f.values_at('method', 'event', 'detail') }
  [['guarded', 'asset.removed?', 'nil excluded'], ['guarded', 'ship(...asset...)', 'nil excluded'],
   ['guarded', 'asset&.publish', 'nil excluded'], ['diverge', 'x.valid?', 'nil excluded'],
   ['diverge', 'notify(...x...)', 'unreachable'], ['false_value', 'x&.to_s', 'nil excluded']].each do |fact|
    raise report.inspect unless proofs.include?(fact)
  end
  raise report.inspect if proofs.any? { |method, event, _| %w[captured mixed].include?(method) || (method == 'nullable' && event == 'x&.publish') }
  raise report.inspect unless proofs.include?(['chain', 'record.owner', 'nil excluded'])
  raise report.inspect unless report['skipped'].size == 3 && report['review'].map { |f| f['detail'] } == ['possible nil receiver from find_by at line 11']
  raise report.inspect unless report['lookups'].map { |q| q.values_at('call', 'parameter') } == [['Subscription.find', 'id'], ['User.find_by', 'id']]
  dot = run.call(0, '--dot')
  raise dot unless dot.include?('style=dashed') && dot.include?('asset&.publish') && dot.include?('Subscription.find')
  text = run.call(0)
  raise text unless text.include?('app/worker.rb:6:') && text.include?('asset&.publish  →  nil excluded by L4') &&
                    text.include?('app/worker.rb:12:') && !text.include?("\e[")
  compiled, err, status = Open3.capture3(ARGV.fetch(0), '--proof', root, '--flow', '--json')
  raise err unless status.success? && JSON.parse(compiled) == report
  run.call(2, '--dot', '--json')
  run.call(2, '--workers')
  # Compare the partition rule with Ruby on both orders, repeats and distinct payloads.
  ['r[1]["event"]', '[r[0], r[1]["event"]]'].each do |key|
    source = <<~RUBY
      def groups(rows)
        rows.uniq { |r| #{key} }.group_by { |owner, _| owner }
      end
    RUBY
    File.write(file, source)
    partitions = JSON.parse(run.call(0, '--json')).fetch('partitions')
    projector = Class.new { class_eval(source) }.new
    collision = [[1, 7], [2, 7]]
    lost = [collision, collision.reverse, [[1, 7], [1, 7]], [[1, 7], [2, 8]]].map do |pairs|
      rows = pairs.map { |id, event| [id, { 'event' => event }] }
      projector.groups(rows).keys != pairs.map(&:first).uniq
    end
    expected = lost.any? ? 'REVIEW' : 'PROVED'
    raise partitions.inspect unless partitions.one? && partitions.first['verdict'] == expected
    raise lost.inspect unless lost == [lost.first, lost.first, false, false]
  end
  File.write(file, "def broken(\n")
  report = JSON.parse(run.call(2, '--json'))
  raise report.inspect unless report['proved'].empty? && report['issues'].first.include?('worker.rb:')
end
