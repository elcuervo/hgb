# frozen_string_literal: true

require_relative 'flow_writes'

module Hgb
  # Source only: send names and locations, never Ruby arguments or literal contents.
  class Flow < Extractor
    ITERATORS = %i[each each_with_index each_with_object map flat_map filter_map select reject find_each].freeze
    LOOKUPS = %i[find find_by find_by! exists?].freeze

    def run
      @slices = []
      @edges = []
      @lookups = []
      @partitions = []
      @writes_model = []
      @skipped = []
      @methods = 0
      root = File.directory?(File.join(@path, 'app')) ? File.join(@path, 'app') : @path
      files = File.directory?(root) ? Dir.glob('**/*.rb', base: root).map { |f| File.join(root, f) } : [root]
      files.each do |file|
        @file = file
        visit(parse(file).value)
      rescue Unsupported, SystemCallError => e
        @issues << e.message
      end
      base = File.directory?(@path) ? @path : File.dirname(@path)
      { base: File.join(base, ''), files: files.size, methods: @methods, slices: @slices, lookups: @lookups, partitions: @partitions,
        edges: @edges, writes: @writes_model, skipped: @skipped, issues: @issues }
    end

    private

    def visit(node, method = nil, cleanup = nil)
      case node
      when Prism::DefNode
        method = node
        cleanup = nil
        @methods += 1
        project(method, method.body) if method.body
      when Prism::BlockNode
        cleanup = nil
        project(method, node.body, block: true) if method && node.body && !node.locals.empty?
      when Prism::LambdaNode, Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode
        method = cleanup = nil
      when Prism::EnsureNode
        cleanup = node
      when Prism::ReturnNode
        edge(method, cleanup, node, 'ensure', 'return') if method && cleanup
      when Prism::CallNode
        if method && !node.safe_navigation? && (source = lookup_source(node.receiver))
          edge(method, node.receiver, node, source, node.name)
        end
      end
      if node.is_a?(Prism::StatementsNode) && node.body.any? { |child| child.is_a?(Prism::DefNode) }
        FlowWrites.new(@file, @writes_model).collect(node.body.grep(Prism::DefNode))
      elsif node.is_a?(Prism::CallNode) && node.name == :group_by && node.receiver.is_a?(Prism::CallNode) && node.receiver.name == :uniq
        partition(node)
      elsif node.is_a?(Prism::CallNode) && ITERATORS.include?(node.name) && node.block.is_a?(Prism::BlockNode)
        params = node.block.parameters
        if params.is_a?(Prism::BlockParametersNode) && params.parameters
          names = params.parameters.requireds.grep(Prism::RequiredParameterNode).map(&:name)
          lookups(node.block.body, node, names) if node.block.body && !names.empty?
        end
      end
      node.compact_child_nodes.each { |child| visit(child, method, cleanup) }
    end

    # Direct receivers and ensure exits need no local binding. Preserve both
    # locations even if the surrounding method cannot be projected.
    def edge(method, from, to, source, target)
      start = from.is_a?(Prism::CallNode) ? from.message_loc : from.location
      finish = to.is_a?(Prism::CallNode) ? to.message_loc || to.location : to.location
      @edges << { file: @file, method: method.name, source:, target:, origin: start.start_line,
                  line: finish.start_line, column: finish.start_column + 1 }
    end

    # Tuple selectors only. Keep the root slot and whether it was used whole,
    # not the literal keys inside a nested payload.
    def selector(expr, names)
      indexes = []
      while expr.is_a?(Prism::CallNode) && expr.name == :[] && !expr.block && !expr.safe_navigation?
        args = expr.arguments&.arguments
        return unless args&.one? && [Prism::IntegerNode, Prism::StringNode, Prism::SymbolNode].include?(args.first.class)
        indexes << args.first
        expr = expr.receiver
      end
      return unless expr.is_a?(Prism::LocalVariableReadNode) && expr.depth.zero? && names.include?(expr.name)
      if names.one?
        index = indexes.pop
        return unless index.is_a?(Prism::IntegerNode) && index.value.between?(0, 65_535)
        slot = index.value
      else
        slot = names.index(expr.name)
      end
      { slot:, whole: indexes.empty? }
    end

    def selectors(call)
      block = call.block
      return unless block.is_a?(Prism::BlockNode) && block.parameters.is_a?(Prism::BlockParametersNode) &&
                    block.body&.is_a?(Prism::StatementsNode) && block.body.body.one? && !call.arguments
      params = block.parameters.parameters
      return unless params && params.compact_child_nodes.all? { |p| p.is_a?(Prism::RequiredParameterNode) }
      names = params.requireds.map(&:name)
      return unless names.uniq == names
      key = block.body.body.first
      parts = key.is_a?(Prism::ArrayNode) ? key.elements : [key]
      fields = parts.map { |part| selector(part, names) }
      fields if !fields.empty? && fields.all?
    end

    def partition(call)
      key = selectors(call.receiver)
      group = selectors(call)
      return unless key && group&.one? && group.first[:whole]
      @partitions << { file: @file, line: call.receiver.message_loc.start_line, group_line: call.message_loc.start_line,
                       key:, group: group.first[:slot] }
    end

    # Only direct arguments from this block, not a same-named nested binding.
    def lookups(node, loop_call, names)
      return if node.is_a?(Prism::BlockNode) || node.is_a?(Prism::DefNode) || node.is_a?(Prism::LambdaNode)
      if node.is_a?(Prism::CallNode) && LOOKUPS.include?(node.name) && node.arguments &&
         (node.receiver.is_a?(Prism::ConstantReadNode) || node.receiver.is_a?(Prism::ConstantPathNode)) &&
         node.receiver.slice.match?(/\A(?:::)?[A-Z]\w*(?:::[A-Z]\w*)*\z/)
        parameter = arguments(node).find { |arg| arg.is_a?(Prism::LocalVariableReadNode) && arg.depth.zero? && names.include?(arg.name) }
        if parameter
          @lookups << { file: @file, line: node.location.start_line, iterator: loop_call.name,
                        start: loop_call.message_loc.start_line, parameter: parameter.name, call: "#{node.receiver.slice}.#{node.name}" }
        end
      end
      node.compact_child_nodes.each { |child| lookups(child, loop_call, names) }
    end

    def arguments(call)
      (call.arguments&.arguments || []).flat_map do |arg|
        next arg unless arg.is_a?(Prism::KeywordHashNode)
        arg.elements.grep(Prism::AssocNode).map(&:value)
      end
    end

    def select_local(node)
      @locals[node.name] = true if node.is_a?(Prism::LocalVariableReadNode) && node.depth.zero?
    end

    def scan(node, nested = false)
      return if node.is_a?(Prism::DefNode)
      nested ||= node.is_a?(Prism::BlockNode) || node.is_a?(Prism::LambdaNode)
      if node.type.to_s.match?(/\Alocal_variable_.*(?:write|target)_node\z/)
        @writes[node.name] += 1
        if !nested && node.is_a?(Prism::LocalVariableWriteNode) && node.depth.zero? && lookup_source(node.value)
          @locals[node.name] = true
        end
      end
      unless nested || @block_scope
        case node
        when Prism::IfNode, Prism::UnlessNode then select_local(node.predicate)
        when Prism::AndNode, Prism::OrNode then select_local(node.left)
        when Prism::CallNode
          select_local(node.receiver) if node.safe_navigation? || %i[nil? !].include?(node.name)
        end
      end
      node.compact_child_nodes.each { |child| scan(child, nested) }
    end

    def project(method, body, block: false)
      @block_scope = block
      @locals = {}
      @writes = Hash.new(0)
      scan(body)
      @locals.each_key do |local|
        @local = local
        @nodes = []
        @bound = 0
        root = lower(body, 0, 0)
        # A write hidden in an opaque expression or captured block would invalidate a guard.
        raise Unsupported, 'unmodeled local write' unless @bound == @writes[local]
        next if @nodes.none? { |n| %w[truth nil safe send pass].include?(n[:op]) }
        @slices << { file: @file, method: method.name, line: method.location.start_line, local:, nodes: @nodes, root: }
      rescue Unsupported => e
        @skipped << "#{@file}:#{method.location.start_line} #{method.name} (#{local}): #{e.message}"
      end
    end

    def read?(node)
      node.is_a?(Prism::LocalVariableReadNode) && node.depth.zero? && node.name == @local
    end

    def lookup_source(node)
      return unless node.is_a?(Prism::CallNode)

      case node.name
      when :find_by then 'find_by'
      when :find, :detect
        node.name if node.block.is_a?(Prism::BlockNode) && !node.arguments
      when :first, :last
        base = node.receiver
        if !node.arguments && !node.block && base.is_a?(Prism::CallNode) && base.name == :split && !base.block
          "split.#{node.name}"
        end
      end
    end

    # Reverse construction: point zero exits. Different continuations consume the
    # expression's truthiness. Equal continuations discard its value, not its effects.
    def point(node, op, yes, no, name = '')
      loc = node.is_a?(Prism::CallNode) ? node.message_loc || node.location : node.location
      @nodes << { op:, name:, line: loc.start_line, column: loc.start_column + 1, yes:, no: }
      @nodes.size
    end

    def unknown(node, yes, no)
      yes == no ? yes : point(node, 'split', yes, no)
    end

    def lower(node, yes, no)
      case node
      when nil then no
      when Prism::StatementsNode
        dest = lower(node.body.last, yes, no)
        (node.body.size - 2).downto(0) { |i| dest = lower(node.body[i], dest, dest) }
        dest
      when Prism::ParenthesesNode then lower(node.body, yes, no)
      when Prism::ElseNode then lower(node.statements, yes, no)
      when Prism::IfNode, Prism::UnlessNode
        positive = lower(node.statements, yes, no)
        negative = lower(node.is_a?(Prism::IfNode) ? node.subsequent : node.else_clause, yes, no)
        positive, negative = negative, positive if node.is_a?(Prism::UnlessNode)
        lower(node.predicate, positive, negative)
      when Prism::AndNode then lower(node.left, lower(node.right, yes, no), no)
      when Prism::OrNode then lower(node.left, yes, lower(node.right, yes, no))
      when Prism::ReturnNode, Prism::NextNode, Prism::BreakNode
        exit_point = point(node, 'return', 0, 0, node.keyword_loc.slice)
        lower(node.arguments, exit_point, exit_point)
      when Prism::LocalVariableReadNode
        read?(node) && yes != no ? point(node, 'truth', yes, no) : unknown(node, yes, no)
      when Prism::LocalVariableWriteNode
        return lower(node.value, yes, no) unless node.name == @local
        @bound += 1
        value = node.value
        source = lookup_source(value)
        op = case value
             when Prism::NilNode then 'set_nil'
             when Prism::FalseNode then 'set_false'
             when Prism::TrueNode, Prism::IntegerNode, Prism::StringNode, Prism::SymbolNode then 'set_truthy'
             else source ? 'lookup' : 'bind'
             end
        dest = point(node, op, yes, no, source || (value.is_a?(Prism::CallNode) ? value.name : ''))
        lower(value, dest, dest)
      when Prism::CallNode then call(node, yes, no)
      when Prism::BeginNode, Prism::RescueModifierNode, Prism::CaseNode, Prism::CaseMatchNode,
           Prism::WhileNode, Prism::UntilNode, Prism::ForNode
        raise Unsupported, node.type.to_s
      when Prism::BlockNode, Prism::LambdaNode, Prism::DefNode, Prism::DefinedNode
        unknown(node, yes, no)
      else
        # ||= and &&= can skip their RHS, including an early return or write.
        raise Unsupported, node.type.to_s if node.type.to_s.end_with?('_or_write_node', '_and_write_node')
        dest = unknown(node, yes, no)
        node.compact_child_nodes.reverse_each { |child| dest = lower(child, dest, dest) }
        dest
      end
    end

    def call(node, yes, no, skipped = no)
      receiver = node.receiver
      if !node.safe_navigation? && !node.arguments && !node.block
        return lower(receiver, no, yes) if node.name == :! && receiver
        return point(node, 'nil', yes, no) if node.name == :nil? && read?(receiver)
        if %i[blank? present?].include?(node.name) && read?(receiver)
          return point(node, 'presence', yes, no, node.name)
        end
      end
      dest = unknown(node, yes, no)
      if node.arguments
        passed = arguments(node).any? { |arg| read?(arg) }
        before = @bound
        dest = point(node, 'pass', dest, dest, node.name) if passed
        dest = lower(node.arguments, dest, dest)
        raise Unsupported, 'argument rebinds passed local' if passed && before != @bound
      end
      if read?(receiver)
        return point(node, 'safe', dest, skipped, node.name) if node.safe_navigation?
        return point(node, 'send', dest, dest, node.name)
      end
      if node.safe_navigation?
        dest = unknown(node, dest, skipped)
        # A nil shortcut propagates through an entire &. chain. A dispatched
        # call may still return false (which does not take the shortcut).
        if receiver.is_a?(Prism::CallNode) && receiver.safe_navigation?
          return call(receiver, dest, dest, skipped)
        end
      end
      receiver ? lower(receiver, dest, dest) : dest
    end
  end
end
