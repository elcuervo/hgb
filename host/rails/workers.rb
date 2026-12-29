# frozen_string_literal: true

require 'yaml'

module Hgb
  # Project code is input to Prism only. Keep argument expressions out of
  # the wire format: they can be sensitive and we need only their shape.
  class Workers < Extractor
    def run
      @jobs = []
      @calls = []
      @bases = ['ActiveJob::Base', 'ApplicationJob', *@options[:worker_bases]]
      root = File.directory?(File.join(@path, 'app')) ? File.join(@path, 'app') : @path
      files = File.directory?(root) ? Dir.glob('**/*.rb', base: root) : []
      files.each do |file|
        @file = File.join(root, file)
        visit(parse(@file).value, [])
      rescue Unsupported, SystemCallError => e
        @issues << e.message
      end
      queues = registry if @options[:queues]
      { files: files.size, jobs: @jobs, calls: @calls, issues: @issues,
        registry: !queues.nil?, queues: queues || [] }
    end

    private

    def registry
      dir = File.expand_path(@options[:queues], @path)
      paths = Dir.glob('*.{yml,yaml}', base: dir)
      raise Unsupported, "#{dir}: no queue definitions" if paths.empty?
      paths.flat_map do |file|
        path = File.join(dir, file)
        source = File.read(path)
        raise Unsupported, "#{path}: dynamic queue configuration" if source.include?('<%')
        data = YAML.safe_load(source, filename: path, permitted_classes: [Symbol])
        queues = data.is_a?(Hash) && (data[:queues] || data['queues'])
        raise Unsupported, "#{path}: expected a queues array" unless queues.is_a?(Array)
        queues.map do |entry|
          entry = entry.first if entry.is_a?(Array) && entry.size == 2 && entry.last.is_a?(Integer)
          raise Unsupported, "#{path}: expected a queue name or [name, weight]" unless entry.is_a?(String) || entry.is_a?(Symbol)
          entry.to_s
        end
      end.uniq
    rescue Unsupported, Psych::Exception, SystemCallError => e
      @issues << e.message
      nil
    end

    def location(node)
      "#{@file}:#{node.location.start_line}:#{node.location.start_column + 1}"
    end

    def constant(node)
      return node.slice if node.is_a?(Prism::ConstantReadNode)
      node.slice if node.is_a?(Prism::ConstantPathNode) && node.slice.match?(/\A(?:::)?[A-Z]\w*(?:::[A-Z]\w*)*\z/)
    end

    def visit(node, nesting)
      case node
      when Prism::ClassNode, Prism::ModuleNode
        path = constant(node.constant_path)
        return unless path
        name = path.start_with?('::') ? path.delete_prefix('::') : [nesting.first, path].compact.join('::')
        if node.is_a?(Prism::ClassNode) && @bases.include?(constant(node.superclass)&.delete_prefix('::'))
          job(name, node)
        end
        nesting = [name, *nesting]
      when Prism::CallNode
        if %i[perform_later perform_now].include?(node.name) && (receiver = constant(node.receiver))
          names = receiver.start_with?('::') ? [] : nesting.map { |scope| "#{scope}::#{receiver}" }
          invocation(node, names << receiver.delete_prefix('::'))
        end
      end
      node.compact_child_nodes.each { |child| visit(child, nesting) }
    end

    def job(name, node)
      body = node.body.is_a?(Prism::StatementsNode) ? node.body.body : []
      methods = body.grep(Prism::DefNode).reject(&:receiver).group_by(&:name)
      calls = body.grep(Prism::CallNode).reject(&:receiver)
      queues = calls.select { |call| call.name == :queue_as }
      queue = queues.first&.arguments&.arguments&.first
      literal = queue.is_a?(Prism::SymbolNode) || queue.is_a?(Prism::StringNode)
      dynamic = !queues.empty? && (!literal || queue.unescaped.empty? || queues.size != 1 || queues.first.block)
      iteration = @options[:iteration_module] && calls.any? do |call|
        call.name == :include && call.arguments&.arguments&.any? { |arg| constant(arg) == @options[:iteration_module] }
      end
      candidates = methods.fetch(iteration ? :build_enumerator : :perform, [])
      definition = candidates.first if candidates.one?
      params = definition&.parameters
      known = definition && !params&.keyword_rest.is_a?(Prism::ForwardingParameterNode)
      each = methods.fetch(:each_iteration, [])
      if iteration
        known &&= !methods.key?(:perform) && each.one? && fixed?(params) && fixed?(each.first.parameters) &&
                  params.keywords.map(&:name) == [:cursor] && each.first.parameters.keywords.empty?
      end
      params = nil unless known
      keywords = iteration ? [] : params&.keywords || []
      required = (params&.requireds || []).size + (params&.posts || []).size
      @jobs << { name:, at: location(definition || node), known: !!known, iteration: !!iteration,
                 each_at: location(each.first || node), each_count: iteration && known ? each.first.parameters.requireds.size : 0,
                 queue: literal ? queue.unescaped : '', queue_at: location(queues.first || node), dynamic: !!dynamic,
                 min: required, max: required + (params&.optionals || []).size, rest: !!params&.rest,
                 accepts: keywords.map(&:name), required: keywords.grep(Prism::RequiredKeywordParameterNode).map(&:name),
                 extra: params&.keyword_rest.is_a?(Prism::KeywordRestParameterNode),
                 forbid: params&.keyword_rest.is_a?(Prism::NoKeywordsParameterNode) }
    end

    def fixed?(params)
      params && !params.rest && !params.keyword_rest && params.optionals.empty? && params.posts.empty?
    end

    def invocation(node, names)
      args = node.arguments&.arguments || []
      keywords = args.last.is_a?(Prism::KeywordHashNode) ? args.last.elements : []
      keys = keywords.filter_map { |pair| pair.key.unescaped if pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) }
      dynamic = keys.size != keywords.size || args.any? { |arg| arg.is_a?(Prism::SplatNode) || arg.is_a?(Prism::ForwardingArgumentsNode) }
      @calls << { names:, at: location(node), count: args.length - (keywords.empty? ? 0 : 1), keys:, dynamic: }
    end
  end
end
