# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-returns') do |dir|
  hgb = File.expand_path(ARGV.fetch(0))
  env = { 'PATH' => '', 'HGB_RAILS_RUBY' => '/no/ruby', 'HGB_RAILS_FRONTEND' => '/no/prism' }
  scan = lambda do |path, *args|
    out, err, status = Open3.capture3(env, hgb, 'verify', path, '--bugs', '--runtime', 'blood', '--json', *args)
    raise "#{err} #{out}" unless status.success?
    JSON.parse(out).fetch('findings')
  end
  source = <<~'RUBY'
    class Catalog
      resource :inbox do
        route_param :owner do
          put 'seen' do
            rows = Message.where(owner: current_user).unread
            if rows.update_all(seen: true)
              status 204
            else
              status 422
            end
          end
        end
      end
      rescue_from :all do |err|
        lines = err.backtrace
        lines.reject! { |line| line.empty? }.join(',')
      end
      def refresh(results)
        results.each do |result|
          candidate = result.items.first&.key.to_i
          Pick.create_with(entry_id: candidate).find_or_create_by(group: result.group)
        end
      end
      def limit
        params[:limit].to_i || 20
      end
    end
  RUBY
  before = File.join(dir, 'original.rb')
  after = File.join(dir, 'revision.rb')
  File.write(before, source)
  report = scan.call(before)
  kinds = %w[check-then-insert create-only missing-id row-count-guard unchanged-array unreachable-default]
  raise report.inspect unless report.map { |f| f['kind'] }.sort == kinds
  guard = report.find { |f| f['kind'] == 'row-count-guard' }
  raise guard.inspect unless guard.values_at('method', 'scope', 'line') == ['<put block>', 'Catalog', 6]
  by_kind = report.to_h { |f| [f.fetch('kind'), f] }
  %w[row-count-guard unreachable-default].each do |kind|
    raise by_kind[kind].inspect unless by_kind.fetch(kind).fetch('verdict') == 'PROVED'
  end
  { 'unchanged-array' => [0], 'missing-id' => [0], 'create-only' => [1, 2] }.each do |kind, inputs|
    raise by_kind[kind].inspect unless by_kind.fetch(kind).values_at('verdict', 'inputs') == ['COUNTEREXAMPLE', inputs]
  end
  fixed = source.sub('if rows.update_all(seen: true)', 'rows.update_all(seen: true)')
                .sub(/ +else\n +status 422\n +end\n/, '')
                .sub('lines.reject!', 'lines.reject')
                .sub('candidate = result.items.first&.key.to_i', "item = result.items.first\n      next unless item")
                .sub('Pick.create_with(entry_id: candidate).find_or_create_by(group: result.group)',
                     'Pick.upsert({ group: result.group, entry_id: item.key }, unique_by: :group)')
                .sub('params[:limit].to_i || 20', '(params[:limit] || 20).to_i')
  File.write(after, fixed)
  changes = scan.call(after, '--against', before)
  raise changes.inspect unless changes.map { |f| f['kind'] }.sort == kinds && changes.all? { |f| f['revision'] == 'removed' }

  # CRuby exercises the actual Array and safe-navigation contracts; Blood
  # evaluates the reduced return values without loading application code.
  [Array.new(by_kind['unchanged-array'].fetch('inputs').first), ['app.rb:1']].each do |lines|
    original = lines.dup
    rejected = lines.reject! { |line| line.empty? }
    raise unless rejected.nil? && lines == original
  end
  File.write(after, source.sub('line.empty?', "line.include?('vendor')"))
  filtered = scan.call(after).find { |f| f['kind'] == 'unchanged-array' }
  raise filtered.inspect unless filtered.values_at('verdict', 'inputs') == ['COUNTEREXAMPLE', [1]]
  error = RuntimeError.new
  error.set_backtrace(Array.new(filtered.fetch('inputs').first, ''))
  begin
    error.backtrace.reject! { |line| line.include?('vendor') }.join(',')
    raise 'expected nil.join on an unchanged nonempty backtrace'
  rescue NoMethodError => e
    raise unless e.receiver.nil? && e.name == :join
  end
  raise unless ['vendor/a.rb', 'app.rb'].reject! { |line| line.include?('vendor') }.join(',') == 'app.rb'
  row = {}
  old, current = by_kind['create-only'].fetch('inputs')
  [old, current].each { |id| row[:fixed] ||= id }
  raise unless row[:fixed] == old && row[:fixed] != current
  affected = guard.fetch('inputs').first
  expected = [affected ? 204 : 422, affected.positive?, [].first&.key.to_i, nil.to_i || 20]
  raise expected.inspect unless expected == [204, false, 0, 0]
  witness = File.join(dir, 'witness.rb')
  File.write(witness, <<~RUBY)
    rows = #{affected}
    if rows
      puts 204
    else
      puts 422
    end
    puts rows.positive?
    puts [].first.to_i
    puts(nil.to_i || 20)
  RUBY
  out, err, status = Open3.capture3(env, hgb, 'run', witness, '--runtime', 'blood')
  raise "#{err} #{out}" unless status.success? && out.lines.map(&:chomp) == expected.map(&:to_s)
end
