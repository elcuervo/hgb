# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-repeat') do |root|
  source = <<~'RUBY'
    # frozen_string_literal: false
    class Report
      attr_accessor :limit, :kind
      HIDDEN = Class.new

      def percent
        return if limit.nil?
        return 0 if limit.zero?
        (100.0 / limit).to_i
      end

      def low
        percent.nil? || percent < 50
      end

      def consume
        return if @limit.nil?
        @limit = nil
        10
      end

      def stale
        consume.nil? || consume < 50
      end

      def self.tokens(text)
        return if text.start_with?('#')
        text = text.gsub(/!/, '')
        separator = %r{[,-]}
        text.downcase.strip.split(separator)
      end

      def self.head(raw)
        parts = tokens(raw)
        parts&.first
      end

      def self.label(text)
        key = head(text)
        return if key.nil?
        tokens(text).join(' ')
      end

      def self.changed(text)
        key = head(text)
        return if key.nil?
        text.replace('#hidden')
        tokens(text).join(' ')
      end

      def construct(pairs)
        Hash[*pairs]
      end

      def rows
        return if @kind == HIDDEN
        pairs = [:count, 2]
        construct(pairs)
      end

      def render
        return if @kind == HIDDEN
        out = ''
        out << <<~HEADER
          Totals
        HEADER
        rows.each { |k, v| out << "#{k}=#{v}" }
        out
      end

      def switched
        return if @kind == HIDDEN
        @kind = HIDDEN
        rows.each { |k, v| [k, v] }
      end
    end
  RUBY
  file = File.join(root, 'report.rb')
  File.write(file, source)
  env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/no/prism', 'HGB_RAILS_RUBY' => '/no/ruby' }
  raw, err, status = Open3.capture3(env, File.expand_path(ARGV.fetch(0)), 'verify', root, '--bugs', '--runtime', 'blood', '--json')
  raise "#{raw}\n#{err}" unless status.success?
  findings = JSON.parse(raw).fetch('findings').select { |f| f['kind'] == 'nil-return' }
  expected = { 'low' => 'PROVED', 'self.label' => 'PROVED', 'render' => 'PROVED',
               'stale' => 'REVIEW', 'self.changed' => 'REVIEW', 'switched' => 'REVIEW' }
  raise findings.inspect unless findings.map { |f| f.values_at('method', 'verdict') }.sort == expected.sort
  findings.each do |f|
    next unless f['verdict'] == 'PROVED'
    raise f.inspect unless f['inputs'] == [0, 1] && !f.fetch('evidence').empty? && f.fetch('trace').length >= 4
  end

  report = Module.new.tap { |mod| mod.module_eval(source, file) }.const_get(:Report)
  subject = report.new
  { nil => true, 0 => true, 2 => false, 3 => true }.each do |limit, expected_low|
    subject.limit = limit
    raise unless subject.low == expected_low
  end
  raise unless report.label('#abc').nil? && report.label('').nil? && report.label('HELLO-world!') == 'hello world'
  subject.kind = report::HIDDEN
  raise unless subject.render.nil?
  subject.kind = String
  raise unless subject.render == "Totals\ncount=2"
  { :< => -> { subject.stale }, join: -> { report.changed(+'ok') }, each: -> { subject.switched } }.each do |name, call|
    call.call
    raise "expected nil.#{name}"
  rescue NoMethodError => e
    raise unless e.receiver.nil? && e.name == name
  end
end
