# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-constraints') do |root|
  Dir.mkdir("#{root}/app")
  path = "#{root}/app/pricing.rb"
  File.write(path, <<~'RUBY')
    raise 'analysis must not run application code'
    def contradictory(count, price)
      return if count.nil? || price.nil?
      return unless count > 1 && price > 2
      return :bad if price <= 2 || count.nil?
    end
    def alias_guard(x, y)
      saved = x
      return if saved.nil?
      return unless y
      return if x.nil?
    end
    def inverted(start, finish)
      return unless start < finish
      return :bad if finish <= start
    end
    def transitive(start, finish)
      return unless start < finish
      return unless finish <= 3
      return :bad if start >= 3
    end
    def same_value(count, limit)
      return unless count == limit
      return unless limit.zero?
      9 / count
    end
    def joined(flag)
      if flag
        count = 3
      else
        count = 5
      end
      return :bad if count < 3
    end
    def truthy_zero
      count = 0
      return unless count
    end
    def quota(count)
      return if count < 0 || count >= 1
      8 / count
    end
    def discounted(price)
      return unless price == 4
      12 / (price - 4)
    end
    def possible_zero(count)
      return unless count.between?(-1, 1)
      17 / count
    end
    def last_slot
      rows = [1, 2]
      rows[rows.length]
    end
    def before_start
      [1, 2][-3]
    end
    def window(index)
      return unless index.between?(-2, 2)
      [1, 2][index]
    end
    def strict_lookup
      [1].fetch(-2)
    end
    def normalized
      [1, 2][-2]
      [1, 2][-1]
    end
    def bounded(index)
      return unless index >= -2 && index < 2
      [1, 2][index]
    end
    def guarded(count)
      return unless count.between?(-2, 2)
      return if count.zero?
      8 / count
    end
    def changed(count, refresh)
      return unless count.zero?
      count = next_count if refresh
      9 / count
    end
    def copied(count)
      original = count
      return if original.nil?
      count = next_count
      return if count.nil?
    end
    def different_orders(start, finish)
      return unless start < finish
      start = next_count
      return if finish < start
    end
    def captured(count, items)
      return unless count.zero?
      items.each { count = 1 }
      10 / count
    end
    def stale_shape
      rows = [1, 2]
      copy = rows
      copy << 3
      rows[2]
    end
    def effects
      rows = [1, 2]
      grow(rows)
      rows[2]
    end
    def repeated(flag)
      n = 0
      while flag
        n = 3
      end
      8 / n
    end
    def widening(flag)
      count = flag ? -1 : 1
      3 / count
    end
    def boolean(value)
      return if value
      return if value.nil?
    end
    def short_circuit(count)
      return unless count.zero?
      count.nonzero? && 42 / count
    end
    def decimal(value)
      value.to_f / 0
    end
    def expanded(rows)
      [*rows][1]
    end
    def mixed
      return if 1.0 == 1
      1.5 / 0
    end
    def abrupt
      return 0
      8 / 0
    end
  RUBY
  File.open(path, 'a') { |f| f.puts "def large; [#{(['1'] * 129).join(',')}][129]; end" }
  output, err, status = Open3.capture3(ARGV.fetch(0), 'verify', root, '--bugs', '--json')
  raise "#{output}\n#{err}" unless status.success?
  report = JSON.parse(output)
  raise report.inspect unless report.fetch('issues').empty?
  rows = report.fetch('findings').select { |f| %w[unreachable-guard zero-divisor out-of-range-index].include?(f.fetch('kind')) }
  proofs = %w[contradictory alias_guard inverted transitive joined truthy_zero]
  division = { 'quota' => [8, 0], 'discounted' => [12, 0], 'possible_zero' => [17, 0], 'same_value' => [9, 0] }
  indices = { 'last_slot' => [2, 2], 'before_start' => [2, -3], 'window' => [2, 2], 'large' => [129, 129], 'strict_lookup' => [1, -2] }
  raise rows.inspect unless rows.map { |f| f.fetch('method') }.sort == (proofs + division.keys + indices.keys).sort
  rows.each do |f|
    name = f.fetch('method')
    raise f.inspect if f.fetch('trace').empty?
    if proofs.include?(name)
      raise f.inspect unless f.fetch('kind') == 'unreachable-guard' && f.fetch('verdict') == 'PROVED'
      next
    end
    raise f.inspect unless f.fetch('verdict') == 'COUNTEREXAMPLE'
    a, b = f.fetch('inputs')
    if division.key?(name)
      raise f.inspect unless [a, b] == division.fetch(name) && f.fetch('kind') == 'zero-divisor' && f.fetch('replay') == 'division'
      begin
        a / b
        raise f.inspect
      rescue ZeroDivisionError
        # The isolated operand model agrees with CRuby.
      end
    else
      raise f.inspect unless [a, b] == indices.fetch(name) && f.fetch('kind') == 'out-of-range-index'
      replay = a <= 128 && name != 'strict_lookup' ? 'index' : ''
      raise f.inspect unless f.fetch('replay') == replay && Array.new(a, true)[b].nil?
    end
  end
end
