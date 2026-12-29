# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-collections') do |root|
  source = <<~'RUBY'
    class Order
      def initialize(ids)
        @ids = ids
      end

      def reorder(records)
        rows = records.all
        return unless rows.size == @ids.length
        records.transaction do
          @ids.each.with_index(1) do |requested, position|
            item = rows.detect { |row| row.id == requested }
            next if item.position == position
            item.position = position
          end
        end
      end

      def distinct(rows, ids)
        return if ids.length != rows.size || ids.uniq.size != ids.size
        ids.each { |key| rows.find { |entry| key == entry.id }.position }
      end

      def valid(rows, ids)
        return unless rows.size == ids.count
        return unless ids.all? { |id| rows.map(&:id).include?(id) }
        ids.each { |key| rows.find { |entry| entry.id == key }.position }
      end

      def checked(rows, ids)
        return unless ids.size == rows.size && rows.map(&:id).sort == ids.sort
        ids.each { |key| rows.find { |row| row.id == key }.position }
      end

      def exact(rows, ids)
        return unless ids.sort == rows.map { |row| row.id }.sort
        ids.each { |key| rows.find { |row| row.id == key }.position }
      end

      def bigger(rows, ids)
        return unless rows.length == ids.size && ids.size > 2
        ids.each { |id| rows.find { |r| r.id == id }.position }
      end

      def unrelated(rows, ids, other)
        return unless rows.size == ids.length
        other.each { |id| rows.find { |r| r.id == id }.position }
      end

      def wrong_parameter(rows, ids)
        return unless rows.length == ids.size
        ids.each_with_index { |value, index| rows.find { |r| r.id == index }.position }
      end

      def safe(rows, ids)
        ids.each do |key|
          result = rows.detect { |row| row.id == key }
          next unless result
          result.position
        end
      end

      def guarded(rows)
        record = rows.find_by(id: 1)
        return if record.blank?
        record.position
      end

      def fresh(rows)
        record = rows.find_by(id: 1)
        return unless record
        record = rows.find_by(id: 2)
        record.position
      end

      def tail(text)
        text.split('/').last.delete('@')
      end

      def head(text)
        parts = text.split('@')
        part = parts.first
        part.downcase
      end

      def controls(rows, text)
        rows.find(5).position
        rows.find_by!(id: 1).position
        rows.find(-> { 0 }) { false }.positive?
        rows.find { false }&.position
        value = rows.find { false } || 0
        value.positive?
        text.split('/').last.to_s
        text.split('/').first(2).size
        text.split('/').first&.strip
        text.split('/').last || 'none'
        parts = text.split('/')
        return if parts.empty?
        parts.last.strip
      end

      def safe_chain(rows)
        row = rows.find_by(id: 1)
        return row.owner if row&.owner&.active?
        nil
      end

      def from_attribute
        photo_url.split('/').last.match?(/image/)
      end

      def other_edge(rows)
        row = rows.find_by(id: 1)
        return if row&.owner&.active?
        row.owner
      end

      def repair(rows)
        row = rows.find_by(id: 1)
        if row.nil?
          row = rows.create_or_find_by!(id: 1)
        end
        row.owner
      end

      def missing_assignment(rows)
        row = rows.find_by(id: 1)
        if row.nil?
          rows.create_or_find_by!(id: 1)
        end
        row.owner
      end

      def custom_exit(rows)
        row = rows.find_by(id: 1)
        context.fail! unless row
        row.owner
      end

      def guarded_head(text)
        name = text.split('/').first
        name && name.strip
      end

      def count_guard(text)
        pieces = text.split('/')
        return if pieces.length.zero?
        pieces.last.delete('@')
      end

      def fallback(text)
        piece = text.split('/').first
        piece ||= ''
        piece.strip
      end

      def filtered(rows)
        rows.select { |row| row.id == 1 }.first.position
      end

      def indexed(rows)
        by_key = rows.to_h { |item| [item[:event], item] }
        by_key.values.group_by { |row| row[:tenant] }
      end

      def scoped(rows)
        rows.to_h { |r| [[r[:tenant], r[:event]], r] }.values.group_by { |r| r[:tenant] }
      end
    end

    class Service
      include Interactor
      def missing(rows)
        row = rows.find_by(id: 1)
        context.fail! if row.nil?
        row.owner
      end

      def other_context(rows, context)
        row = rows.find_by(id: 1)
        context.fail! if row.nil?
        row.owner
      end
    end
  RUBY
  file = File.join(root, 'order.rb')
  File.write(file, source)
  raw, err, status = Open3.capture3(ARGV.fetch(0), 'verify', root, '--bugs', '--json')
  raise "#{raw}\n#{err}" unless status.success?
  kinds = %w[collection-membership collection-duplicates empty-split nil-lookup group-key-loss]
  findings = JSON.parse(raw).fetch('findings').select { |f| kinds.include?(f['kind']) }
  expected = {
    'reorder' => %w[collection-duplicates collection-membership],
    'from_attribute' => %w[empty-split],
    'other_edge' => %w[nil-lookup], 'missing_assignment' => %w[nil-lookup],
    'other_context' => %w[nil-lookup], 'custom_exit' => %w[nil-lookup],
    'distinct' => %w[collection-membership], 'valid' => %w[collection-duplicates],
    'bigger' => %w[collection-duplicates collection-membership],
    'wrong_parameter' => %w[nil-lookup], 'unrelated' => %w[nil-lookup], 'fresh' => %w[nil-lookup],
    'head' => %w[empty-split], 'tail' => %w[empty-split], 'indexed' => %w[group-key-loss], 'filtered' => %w[nil-lookup]
  }
  actual = findings.group_by { |f| f['method'] }.transform_values { |group| group.map { |f| f['kind'] }.sort }
  raise findings.inspect unless expected == actual

  # Run only the fixed fixture above, using the exact solver witnesses.
  order = Module.new.tap { |mod| mod.module_eval(source.split('class Service').first, file) }.const_get(:Order)
  row = Struct.new(:id, :position)
  records = Struct.new(:all) { def transaction = yield }
  findings.each do |finding|
    name, verdict, replay, inputs = finding.values_at('method', 'verdict', 'replay', 'inputs')
    case finding['kind']
    when 'collection-membership', 'collection-duplicates'
      duplicate = finding['kind'] == 'collection-duplicates'
      raise finding.inspect unless verdict == 'COUNTEREXAMPLE' && replay == (duplicate ? 'duplicates' : 'membership')
      count, *ids = inputs
      raise finding.inspect unless count == ids.size && count == (name == 'bigger' ? 3 : duplicate ? 2 : 1)
      items = (1..count).map { |id| row.new(id, 0) }
      subject = order.new(ids)
      begin
        name == 'reorder' ? subject.reorder(records.new(items)) : subject.public_send(name, items, ids)
        raise finding.inspect unless duplicate && ids.uniq.size < count && (ids - items.map(&:id)).empty?
        raise finding.inspect if name == 'reorder' && items.map(&:position) != [2, 0]
      rescue NoMethodError => e
        raise unless !duplicate && e.receiver.nil? && e.name == :position
      end
    when 'empty-split'
      if name == 'from_attribute'
        raise finding.inspect unless verdict == 'REVIEW' && finding['trace'].first.include?('photo_url')
        next
      end
      raise finding.inspect unless verdict == 'COUNTEREXAMPLE' && replay == 'split' && inputs.empty?
      begin
        order.new([]).public_send(name, '')
        raise finding.inspect
      rescue NoMethodError => e
        raise unless e.receiver.nil? && e.name == (name == 'head' ? :downcase : :delete)
      end
    else
      raise finding.inspect unless verdict == 'REVIEW' && replay.empty?
    end
  end
  rows = [{ tenant: 1, event: 7 }, { tenant: 2, event: 7 }]
  raise findings.inspect unless order.new([]).indexed(rows).keys == [2] && order.new([]).scoped(rows).keys == [1, 2]
end
