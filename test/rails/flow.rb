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
  # A completed ensure return overrides a pending exception, unlike normal cleanup.
  source = <<~'RUBY'
    def fetch
      yield
    ensure
      return nil
    end
    def clean
      yield
    ensure
      -> { return nil }.call
    end
  RUBY
  File.write(file, source)
  subject = Class.new { class_eval(source) }.new
  raise unless subject.fetch { raise IOError }.nil?
  begin
    subject.clean { raise IOError }
    raise 'cleanup swallowed the exception'
  rescue IOError
  end
  reviews = JSON.parse(run.call(0, '--json')).fetch('review')
  raise reviews.inspect unless reviews.one? && reviews.first.values_at('method', 'line', 'event') == ['fetch', 4, 'return in ensure']
  raise reviews.inspect unless run.call(0).include?('suppress an exception') && run.call(0, '--dot').include?('return in ensure')

  source = <<~'RUBY'
    def direct(rows)
      rows.find { |row| row == 1 }
          .positive?
    end
    def username(text)
      text.split('/').last.delete('@')
    end
    def reviewer(users)
      users.find_by(id: 1).name
    end
    def reorder(ids, rows)
      ids.each do |id|
        item = rows.detect { |row| row == id }
        next if item.positive?
      end
    end
    def guarded(ids, rows)
      ids.each do |id|
        item = rows.find { |row| row == id }
        next unless item
        item.positive?
      end
    end
    def rails(users)
      record = users.find_by(id: 1)
      return if record.blank?
      record.name
    end
    def translations(records)
      records.each do |rows|
        record = rows.find_by(id: 1)
        record.save if record.present?
      end
    end
    def other(rows, text)
      rows.find { true }&.positive?
      rows.find(1).name
      rows.detect(-> { 1 }) { false }.positive?
      rows.find_by!(id: 1).name
      text.split('/').first(1).size
      text.split('/').last.to_i
    end
  RUBY
  File.write(file, source)
  subject = Class.new { class_eval(source) }.new
  report = JSON.parse(run.call(0, '--json'))
  expected = [%w[direct find.positive?], %w[username split.last.delete], %w[reviewer find_by.name], %w[reorder item.positive?]]
  raise report.inspect unless report['review'].map { |f| f.values_at('method', 'event') } == expected
  raise report.inspect unless report['review'].first['line'] == 3 && report['review'].first['detail'].include?('find at line 2')
  raise report.inspect unless report['review'].last['detail'].include?('detect at line 13')
  raise report.inspect unless report['proved'].any? { |f| f.values_at('method', 'event', 'detail') == ['guarded', 'item.positive?', 'nil excluded'] }
  raise report.inspect if report['proved'].any? { |f| %w[rails translations].include?(f['method']) }
  { direct: [[], :positive?], username: ['/', :delete], reorder: [[2], :positive?] }.each do |method, (input, message)|
    args = method == :reorder ? [input, [1]] : [input]
    begin
      subject.public_send(method, *args)
      raise "expected a miss in #{method}"
    rescue NoMethodError => e
      raise unless e.receiver.nil? && e.name == message
    end
  end
  raise unless subject.guarded([2], [1]) == [2] && subject.username('/@name') == 'name'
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
  # A result is a schedule to replay, not a claim that the jobs overlap.
  source = <<~'RUBY'
    def bump(row, delta)
      row.update(total: row.total + delta)
    end
    def snapshot
      update_columns(units: self.units += 1)
    end
    def current(item) = item.quantity || 0
    def increment(item)
      item.quantity = current(item) + 1
      item.save!
    end
    def atomic(id)
      Tally.increment_counter(:total, id)
    end
    def unrelated(row, other)
      row.update(total: other.total + 1)
      row.update(total: row.other + 1)
      row.update(total: row.total + 0)
      row.with_lock { row.update(total: row.total + 1) }
      row.total = row.total + 1
      other.save
    end
  RUBY
  File.write(file, source)
  writes = JSON.parse(run.call(0, '--json')).fetch('writes')
  expected = [['bump', 'total', 'REVIEW'], ['snapshot', 'units', 'REVIEW'], ['increment', 'quantity', 'REVIEW'], ['atomic', 'total', 'PROVED']]
  raise writes.inspect unless writes.map { |w| w.values_at('method', 'field', 'verdict') } == expected
  # Compare the actual keyword expression on concurrent and serial snapshots.
  counter = Class.new { class_eval(source) }.new
  row = Struct.new(:total) { def update(total:) = self.total = total }
  snapshots = [row.new(0), row.new(0)]
  lost = snapshots.map { |r| counter.bump(r, 1) }
  serial = row.new(0)
  2.times { counter.bump(serial, 1) }
  raise writes.inspect unless lost == [1, 1] && serial.total == 2 &&
                              writes.first.fetch('trace').last(2).map { |s| s['action'].split.last.to_i } == lost

  lease = <<~'RUBY'
    def reserve(id)
      row = Ticket.find(id)
      row.with_lock do
        raise Busy if row.started_at && row.started_at > LIMIT.ago
        row.update!(state: :working, started_at: Time.now)
      end
      row
    end
    def deliver(id)
      ticket = reserve(id)
      begin
        perform_work
        ticket.update!(state: :delivered, started_at: nil, finished_at: Time.now)
      rescue StandardError
        ticket.update!(state: :failed, started_at: nil)
        raise
      end
    end
  RUBY
  { '>' => [5, 4, 5, 13, 15], '>=' => [5, 4, 4, 5, 13, 15] }.each do |operator, lines|
    File.write(file, lease.sub('> LIMIT', "#{operator} LIMIT"))
    report = JSON.parse(run.call(0, '--json'))
    write = report.fetch('writes').fetch(0)
    raise write.inspect unless write['verdict'] == 'REVIEW' && write['trace'].map { |s| s['line'] } == lines
    raise write.inspect if write.to_s.include?('delivered')
    raise unless run.call(0).include?('B records completion') && run.call(0, '--dot').include?('B reclaims it')
  end
  File.write(file, lease.sub('ticket.update!(state: :failed', 'Ticket.where(id: id, token: token).update_all(state: :failed'))
  excluded = JSON.parse(run.call(2, '--json'))
  raise excluded.inspect unless excluded.fetch('writes').empty? && excluded['issues'].first.start_with?('no analyzable')
  File.write(file, "def broken(\n")
  report = JSON.parse(run.call(2, '--json'))
  raise report.inspect unless report['proved'].empty? && report['issues'].first.include?('worker.rb:')
end
