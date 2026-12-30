# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-fields') do |root|
  source = <<~'RUBY'
    class Fields
      attr_accessor :path
      ID = /[a-z]/
      TYPES = %w[team group]
      KEY = :usd

      def named
        part = path.split('/').last
        return if !part.match?(ID)
        part
      end

      def self.pick(text)
        parts = text.split('.')
        TYPES.include?(parts.first) ? parts[1] : parts.first
      end

      def self.display(text)
        value = pick(text)
        options = { 'key' => KEY }
        "#{value.downcase}: #{options}"
      end

      def base(text)
        text.split(/[\/\\]/).last
      end

      def upload(line)
        if line && line =~ /path=/
          text = line[/path=(\S+)/, 1]
          label = base(text)
        else
          label = 'default'
        end
        label = label + '-' unless label.end_with?('-')
        label
      end

      def pieces(rows)
        row = rows[0]
        { head: row['name'].split[0], tail: row['name'].split[1..-1].join(' ') }
      end

      def columns(text)
        [text.split(':'), text.split(':')]
      end

      def amounts(data)
        { selected: data.fetch(:values)[KEY], all: data.fetch(:values) }
      end
    end
  RUBY
  file = File.join(root, 'fields.rb')
  File.write(file, source)
  env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/no/prism', 'HGB_RAILS_RUBY' => '/no/ruby' }
  raw, err, status = Open3.capture3(env, File.expand_path(ARGV.fetch(0)), 'verify', root, '--bugs', '--runtime', 'blood', '--json')
  raise "#{raw}\n#{err}" unless status.success?
  findings = JSON.parse(raw).fetch('findings').select { |f| %w[empty-split nil-return common-subexpression].include?(f['kind']) }
  expected = {
    'named' => 'empty-split', 'self.display' => 'nil-return', 'upload' => 'nil-return',
    'pieces' => 'common-subexpression', 'columns' => 'common-subexpression', 'amounts' => 'common-subexpression'
  }
  raise findings.inspect unless findings.map { |f| f.values_at('method', 'kind') }.sort == expected.sort
  findings.each do |f|
    verdict = f['kind'] == 'common-subexpression' ? 'PROVED' : 'COUNTEREXAMPLE'
    raise f.inspect unless f['verdict'] == verdict && !f.fetch('evidence').empty?
  end

  fields = Module.new.tap { |mod| mod.module_eval(source, file) }.const_get(:Fields)
  subject = fields.new
  subject.path = '/'
  { match?: -> { subject.named }, downcase: -> { fields.display('.') }, end_with?: -> { subject.upload('path=/') } }.each do |name, call|
    call.call
    raise "expected nil.#{name}"
  rescue NoMethodError => e
    raise unless e.receiver.nil? && e.name == name
  end
  raise unless fields.display('team.Gold').start_with?('gold:') && subject.upload('path=dir/file') == 'file-'
  raise unless subject.pieces([{ 'name' => ' A  B C ' }]) == { head: 'A', tail: 'B C' }
  left, right = subject.columns('a:b:')
  raise unless left == %w[a b] && left == right && !left.equal?(right) && !left.first.equal?(right.first)
  values = { usd: 7 }
  raise unless subject.amounts(values: values) == { selected: 7, all: values }
end
