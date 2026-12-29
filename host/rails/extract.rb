# frozen_string_literal: true

require 'json'
require 'optparse'
require_relative 'lifecycle'

module Hgb
  class Extractor
    def initialize(path, options)
      @path = File.expand_path(path)
      @options = options
      @issues = []
      @models = []
      @inventory = []
      @matched = false
    end

    def run
      root = File.directory?(File.join(@path, 'app/models')) ? File.join(@path, 'app/models') : @path
      files = File.directory?(root) ? Dir.glob('**/*.rb', base: root).map { |f| File.join(root, f) } : [root]
      files.each do |file|
        result = parse(file)
        comments = result.comments.to_h { |c| [c.location.start_line, c.location.slice] }
        classes(result.value.statements, '', file, comments)
        unless @options[:subject]
          comments.each do |line, text|
            if text.match?(/\A#\s*@(terminal|forbid|actions|initial)\b/)
              @issues << "#{file}:#{line}: place lifecycle rules directly above a class enum"
            end
          end
        end
      rescue Unsupported, SystemCallError => e
        @issues << "#{file}: #{e.message}"
      end
      if @options[:subject] && !@matched
        @issues << "no enum found for #{@options[:subject]}"
      elsif @models.empty? && @issues.empty?
        @issues << 'no lifecycle rule; use --terminal Model.field=label or --forbid Model.field=label with --actions'
      end
      { models: @models, issues: @issues, inventory: @inventory, files: files.size }
    end

    private

    def parse(file)
      result = Prism.parse_file(file)
      unless result.success?
        error = result.errors.first
        raise Unsupported, "#{file}:#{error.location.start_line}: #{error.message}"
      end
      result
    end

    def classes(body, namespace, file, comments)
      return unless body.is_a?(Prism::StatementsNode)
      body.body.each do |node|
        next unless node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode)
        name = namespace + node.constant_path.slice
        classes(node.body, "#{name}::", file, comments)
        next unless node.is_a?(Prism::ClassNode) && node.body.is_a?(Prism::StatementsNode)

        statements = node.body.body
        methods = statements.grep(Prism::DefNode).reject(&:receiver).group_by { |m| m.name.to_s }
        constants = statements.grep(Prism::ConstantWriteNode).group_by(&:name)
        statements.grep(Prism::CallNode).each do |call|
          next unless call.name == :enum && call.receiver.nil?
          extract(name, call, methods, constants, file, comments)
        rescue Unsupported => e
          @issues << "#{file}:#{call.location.start_line}: #{name}: #{e.message}"
        end
      end
    end

    def directives(call, comments)
      rules = {}
      line = call.location.start_line - 1
      while (text = comments[line])
        if (match = text.match(/\A#\s*@(terminal|forbid|actions|initial)\b(.*)/))
          key = match[1].to_sym
          raise Unsupported, "duplicate @#{key}" if rules.key?(key)
          rules[key] = match[2].strip
          comments.delete(line)
        end
        line -= 1
      end
      rules
    end

    def extract(name, call, methods, constants, file, comments)
      args = call.arguments&.arguments || []
      field = args.first
      unless field.is_a?(Prism::SymbolNode)
        raise Unsupported, 'expected enum :field, mapping' unless @options[:subject]
        return
      end
      field = field.unescaped
      subject = "#{name}.#{field}"
      @inventory << subject
      if @options[:subject]
        return unless subject == @options[:subject]
        raise Unsupported, "multiple declarations of #{subject}" if @matched
        @matched = true
        rules = @options
      else
        rules = directives(call, comments)
        return if rules.empty?
      end
      raise Unsupported, 'expected enum :field, mapping' unless (2..3).cover?(args.size) && !call.block
      options = args[2] ? pairs(args[2]) : {}
      unsupported = options.keys - %w[default scopes validate]
      raise Unsupported, "unsupported enum options: #{unsupported.join(', ')}" unless unsupported.empty?
      mapping = enum_mapping(args[1])
      labels = mapping.keys
      initial = rules[:initial]
      unless initial
        if options.key?('default')
          raw = literal(options['default'])
          initial = labels.include?(raw) ? raw : mapping.key(raw)
        else
          initial = mapping.key(schema_default(name, field, file))
        end
      end
      raise Unsupported, "no known initial #{field}; provide --initial or @initial" unless labels.include?(initial)
      actions = rules[:actions].to_s.split(/[\s,]+/).uniq
      raise Unsupported, 'specify --actions or @actions' if actions.empty?
      properties = rules.slice(:terminal, :forbid)
      raise Unsupported, 'expected @terminal or @forbid' if properties.empty?

      machine = Lifecycle.new(field, labels, methods, constants, rules)
      rows = machine.rows(actions)
      properties.each do |property, target|
        raise Unsupported, "unknown #{field} label #{target.inspect}" unless labels.include?(target)
        @models << { subject:, file:, labels:, initial: labels.index(initial), actions:, rows:,
                     assumptions: machine.assumptions, property: property.to_s, target: labels.index(target) }
      end
    end

    def literal(node)
      case node
      when Prism::SymbolNode, Prism::StringNode then node.unescaped
      when Prism::IntegerNode then node.value
      else raise Unsupported, 'expected a literal string, symbol or integer'
      end
    end

    def pairs(hash)
      unless hash.is_a?(Prism::HashNode) || hash.is_a?(Prism::KeywordHashNode)
        raise Unsupported, 'expected a literal mapping'
      end
      hash.elements.each_with_object({}) do |pair, result|
        raise Unsupported, 'dynamic hash entry' unless pair.is_a?(Prism::AssocNode)
        key = literal(pair.key)
        raise Unsupported, "duplicate key #{key}" if result.key?(key)
        result[key] = pair.value
      end
    end

    def enum_mapping(node)
      if node.is_a?(Prism::ArrayNode)
        labels = node.elements.map { |n| literal(n) }
        raise Unsupported, 'duplicate enum label' if labels.uniq.size != labels.size
        mapping = labels.each_with_index.to_h
      elsif node.is_a?(Prism::CallNode) && node.name == :index_by && node.receiver.is_a?(Prism::ArrayNode) &&
            !node.arguments && node.block.is_a?(Prism::BlockArgumentNode) && node.block.expression.is_a?(Prism::SymbolNode) &&
            node.block.expression.unescaped == 'itself'
        mapping = enum_mapping(node.receiver).keys.to_h { |key| [key, key] }
      else
        mapping = pairs(node).transform_values { |v| literal(v) }
      end
      unless mapping.keys.all? { |k| k.is_a?(String) && k.match?(/\A[a-z_]\w*\z/) } && mapping.values.uniq.size == mapping.size
        raise Unsupported, 'expected distinct enum values and simple labels'
      end
      mapping
    end

    def schema_default(name, field, file)
      root = file.split('/app/models/').first
      path = File.join(root, 'db/schema.rb')
      return unless File.file?(path)
      @schema ||= parse(path).value
      # Only conventional table names. An explicit initial label overrides inflection.
      table = name.gsub('::', '_').gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase + 's'
      calls = @schema.statements.body.grep(Prism::CallNode)
      define = calls.find { |c| c.name == :define && c.block.is_a?(Prism::BlockNode) }
      tables = define&.block&.body&.body || []
      create = tables.grep(Prism::CallNode).find do |c|
        c.name == :create_table && literal(c.arguments&.arguments&.first) == table
      end
      return unless create&.block.is_a?(Prism::BlockNode)
      column = create.block.body&.body&.grep(Prism::CallNode)&.find do |c|
        %i[integer string].include?(c.name) && literal(c.arguments&.arguments&.first) == field
      end
      opts = column&.arguments&.arguments&.last
      return unless opts.is_a?(Prism::KeywordHashNode)
      default = pairs(opts)['default']
      literal(default) if default
    end
  end
end

options = {}
parser = OptionParser.new do |p|
  p.banner = 'usage: hgb verify PATH [--terminal Model.field=label | --forbid Model.field=label] [OPTIONS] [--json]'
  p.on('--flow', 'Explore guards, writes and batch operations without loading the app') { options[:flow] = true }
  p.on('--bugs', 'Analyze Ruby methods [--against BEFORE] [--replay] [--json|--html]') { options[:bugs] = true }
  p.on('--dot', 'Render --flow as a Graphviz graph') { options[:dot] = true }
  p.on('--workers', 'Check direct Active Job calls without booting the application') { options[:workers] = true }
  p.on('--worker-base NAME', 'Additional Active Job superclass (repeatable)') { |s| (options[:worker_bases] ||= []) << s }
  p.on('--iteration-module NAME', 'JobIteration mixin with fixed positional arguments') { |s| options[:iteration_module] = s }
  p.on('--queues DIR', 'Require literal queue_as names in a Sidekiq YAML directory') { |dir| options[:queues] = dir }
  %i[terminal forbid].each do |kind|
    p.on("--#{kind} RULE") do |rule|
      subject, target = rule.split('=', 2)
      raise OptionParser::InvalidArgument, rule if options[:subject] || !target || !subject.include?('.')
      options[:subject] = subject
      options[kind] = target
    end
  end
  p.on('--actions METHODS') { |names| options[:actions] = names }
  p.on('--initial LABEL') { |name| options[:initial] = name }
  p.on('--serialized', 'Assume a clean, locked record and no concurrent writes') { options[:serialized] = true }
  p.on('--age SECONDS', Integer, 'Initial updated_at age; freeze the clock') do |seconds|
    raise OptionParser::InvalidArgument, 'negative age' if seconds.negative?
    options[:age] = seconds
  end
  p.on('--inputs JSON', 'Fixed string or null attributes for guards') do |json|
    fields = JSON.parse(json)
    unless fields.is_a?(Hash) && fields.values.all? { |v| v.nil? || v.is_a?(String) }
      raise OptionParser::InvalidArgument, 'expected an object of strings or nulls'
    end
    options[:inputs] = fields
  rescue JSON::ParserError
    raise OptionParser::InvalidArgument, 'invalid JSON inputs'
  end
end
begin
  parser.parse!
  worker_options = %i[workers worker_bases queues iteration_module]
  raise OptionParser::InvalidArgument unless ARGV.one?
  if options[:bugs]
    raise OptionParser::InvalidArgument unless options.keys == [:bugs]
    require_relative 'bugs'
    require_relative 'bug_indexes'
    input = Hgb::Bugs.new(ARGV.first, options).run
    Hgb::BugIndexes.collect(input)
    puts JSON.generate(input)
  elsif options[:flow]
    raise OptionParser::InvalidArgument unless (options.keys - %i[flow dot]).empty?
    require_relative 'flow'
    puts JSON.generate(Hgb::Flow.new(ARGV.first, options).run)
  elsif options[:workers]
    raise OptionParser::InvalidArgument unless (options.keys - worker_options).empty?
    require_relative 'workers'
    puts JSON.generate(Hgb::Workers.new(ARGV.first, options).run)
  else
    raise OptionParser::InvalidArgument unless !options[:dot] && (options.keys & worker_options).empty? && (options.empty? || options[:subject])
    puts JSON.generate(Hgb::Extractor.new(ARGV.first, options).run)
  end
rescue OptionParser::ParseError => e
  warn e.message, parser
  exit 2
end
