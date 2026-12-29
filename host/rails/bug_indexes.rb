# frozen_string_literal: true

module Hgb
  # Only ordinary Rails schema dumps. Never require the schema or evaluate
  # its DSL, predicates, expressions, migrations or model classes.
  module BugIndexes
    module_function

    def collect(input)
      return unless File.basename(input[:base]) == 'app' && !input[:single]
      path = File.join(File.dirname(input[:base]), 'db/schema.rb')
      return unless File.file?(path)
      result = Prism.parse_file(path)
      unless result.success?
        input[:skipped] << 'db/schema.rb: parse error; unique indexes not modeled'
        return
      end
      schema = result.value.statements.body.grep(Prism::CallNode).find do |call|
        call.name == :define && call.receiver&.slice&.match?(/\A(?:::)?ActiveRecord::Schema(?:\[\d+(?:\.\d+)?\])?\z/)
      end
      return unless schema&.block.is_a?(Prism::BlockNode) && schema.block.body.is_a?(Prism::StatementsNode)
      input[:indexes] = schema.block.body.body.grep(Prism::CallNode).flat_map do |call|
        table_indexes(call)
      end
    rescue SystemCallError => e
      input[:skipped] << "db/schema.rb: #{e.class}; unique indexes not modeled"
    end

    def table_indexes(create)
      return [] unless create.name == :create_table && !create.receiver && create.block.is_a?(Prism::BlockNode)
      table = identifier(create.arguments&.arguments&.first)
      return [] unless create.block.parameters.is_a?(Prism::BlockParametersNode) && create.block.body.is_a?(Prism::StatementsNode)
      param = create.block.parameters.parameters&.requireds&.first
      return [] unless table && param.is_a?(Prism::RequiredParameterNode)
      model = table.sub(/ies\z/, 'y').delete_suffix('s').split('_').map(&:capitalize).join
      required = []
      indexes = []
      create.block.body.body.grep(Prism::CallNode).each do |call|
        next unless call.receiver.is_a?(Prism::LocalVariableReadNode) && call.receiver.name == param.name
        arg, options = call.arguments&.arguments
        next unless options.is_a?(Prism::KeywordHashNode) && call.arguments.arguments.size == 2
        next unless options.elements.all? { |pair| pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) }
        opts = options.elements.to_h { |pair| [pair.key.unescaped, pair.value] }
        if call.name == :index
          next unless opts['unique'].is_a?(Prism::TrueNode) && !opts.key?('where') && arg.is_a?(Prism::ArrayNode)
          columns = arg.elements.map { |column| identifier(column) }
          next if columns.empty? || columns.any?(&:nil?)
          indexes << { table:, model:, columns:, line: call.location.start_line }
        elsif opts['null'].is_a?(Prism::FalseNode)
          required << identifier(arg)
        end
      end
      indexes.select { |index| (index[:columns] - required).empty? }
    end

    def identifier(node)
      return unless node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)
      node.unescaped if node.unescaped.match?(/\A[a-z][a-z0-9_]*\z/)
    end
  end
end
