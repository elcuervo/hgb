# frozen_string_literal: true

require_relative 'flow'

module Hgb
  # Structural facts only. Node zero is absent; child IDs precede their parent.
  # Keep literal string equality within a method without exporting the strings.
  class Bugs < Flow
    def run
      @methods = []
      @partitions = []
      @writes_model = []
      @skipped = []
      root = File.directory?(File.join(@path, 'app')) ? File.join(@path, 'app') : @path
      base = File.directory?(root) ? root : File.dirname(root)
      files = File.directory?(root) ? Dir.glob('**/*.rb', base: root) : [File.basename(root)]
      files.each do |file|
        @file = file
        body = parse(File.join(base, file)).value.statements
        declarations(body, '', false)
        project_body('<main>', '', body, [], 1) if body.body.any? { |n| !declaration?(n) }
      rescue Unsupported, SystemCallError => e
        @issues << "#{file}: #{e.message}"
      end
      { base:, files: files.size, single: !File.directory?(root), methods: @methods,
        partitions: @partitions, writes: @writes_model, skipped: @skipped, issues: @issues }
    end

    private

    def declaration?(node)
      node.is_a?(Prism::DefNode) || node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::SingletonClassNode)
    end

    def interactor?(node)
      return false unless node.is_a?(Prism::ClassNode) && node.body.is_a?(Prism::StatementsNode)

      node.body.body.any? do |statement|
        statement.is_a?(Prism::CallNode) && statement.receiver.nil? && statement.name == :include &&
          statement.arguments&.arguments&.any? { |arg| %w[Interactor ::Interactor].include?(constant(arg)) }
      end
    end

    def declarations(node, scope, singleton, interactor = false)
      case node
      when Prism::DefNode
        if node.receiver && !node.receiver.is_a?(Prism::SelfNode)
          @skipped << "#{@file}:#{node.location.start_line} dynamic method owner"
          return
        end
        name = singleton || node.receiver ? "self.#{node.name}" : node.name.to_s
        params = node.parameters&.compact_child_nodes&.filter_map { |p| p.name.to_s if p.respond_to?(:name) && p.name } || []
        required = node.parameters&.requireds || []
        positional = required.size == params.size && required.all? { |p| p.is_a?(Prism::RequiredParameterNode) } ? required.size : 0
        project_body(name, scope, node.body, params, node.location.start_line, interactor && !singleton && !node.receiver, positional)
      when Prism::ClassNode, Prism::ModuleNode
        path = constant(node.constant_path)
        return @skipped << "#{@file}:#{node.location.start_line} dynamic scope" unless path
        nested = path.start_with?('::') || scope.empty? ? path.delete_prefix('::') : "#{scope}::#{path}"
        declarations(node.body, nested, false, interactor?(node)) if node.body
      when Prism::SingletonClassNode
        return @skipped << "#{@file}:#{node.location.start_line} dynamic singleton scope" unless node.expression.is_a?(Prism::SelfNode)
        declarations(node.body, scope, true) if node.body
      when Prism::LambdaNode then nil
      else
        if node.is_a?(Prism::StatementsNode)
          defs = node.body.grep(Prism::DefNode)
          FlowWrites.new(@file, @writes_model, scope:, singleton:).collect(defs) unless defs.empty?
        end
        node.compact_child_nodes.each { |child| declarations(child, scope, singleton, interactor) }
      end
    end

    def constant(node)
      case node
      when Prism::ConstantReadNode then node.name.to_s
      when Prism::ConstantPathNode
        return "::#{node.name}" unless node.parent
        prefix = constant(node.parent)
        "#{prefix}::#{node.name}" if prefix
      end
    end

    def project_body(method, scope, body, params, line, interactor = false, positional = 0)
      @scope = scope
      @method = method
      @nodes = [{ kind: 'none', name: '', line: 0, column: 0, args: [] }]
      @strings = {}
      @opaque = {}
      root = emit(body)
      @methods << { file: @file, scope:, method:, line:, params:, signature: { positional: }, nodes: @nodes, root:, interactor: }
      unless @opaque.empty?
        @skipped << "#{@file}:#{line} #{method}: opaque #{@opaque.keys.join(', ')}"
      end
    rescue Unsupported => e
      @skipped << "#{@file}:#{line} #{method}: #{e.message}"
    end

    def add(node, kind, name = '', args = [])
      loc = node.is_a?(Prism::CallNode) ? node.message_loc || node.location : node.location
      @nodes << { kind:, name: name.to_s, line: loc.start_line, column: loc.start_column + 1, args: }
      @nodes.length - 1
    end

    def literal_id(text)
      @strings[[text.encoding, text]] ||= @strings.size + 1
    end

    # The temporary name cannot collide with a Ruby local. Reading a saved
    # operand rather than sharing its node keeps side effects single-shot.
    def capture(node, value)
      add(node, 'set', "@<#{@nodes.length}>", [value])
    end

    def saved(node, id)
      add(node, 'read', @nodes[id][:name])
    end

    def compound(node, previous, child)
      value = emit(node.value, child)
      if node.respond_to?(:binary_operator)
        yield add(node, 'call', node.binary_operator, [previous, value])
      else
        kind = node.operator == '||=' ? 'or' : 'and'
        add(node, kind, '', [previous, yield(value)])
      end
    end

    def compound_send(node, child)
      indexed = node.respond_to?(:arguments)
      indices = indexed && node.arguments ? node.arguments.arguments : []
      # Replaying a splat or block on the setter would coerce it twice.
      return opaque(node, child) if indexed && (node.block || indices.any? { |i| i.is_a?(Prism::SplatNode) || i.is_a?(Prism::KeywordHashNode) })

      receiver = capture(node.receiver, emit(node.receiver, child))
      keys = indices.map { |i| capture(i, emit(i, child)) }
      operands = [receiver, *keys]
      getter = add(node, 'call', indexed ? :[] : node.read_name, operands.map { |i| saved(node, i) })
      update = compound(node, getter, child) do |value|
        # Attribute assignment evaluates to the argument, not the setter's return.
        result = capture(node.value, value)
        args = operands.map { |i| saved(node, i) }
        args << saved(node.value, result)
        setter = add(node, 'call', indexed ? :[]= : node.write_name, args)
        add(node, 'seq', '', [result, setter, saved(node.value, result)])
      end
      unless keys.empty?
        keys << update
        update = add(node, 'seq', '', keys)
      end
      if node.safe_navigation?
        missing = add(node, 'call', :nil?, [saved(node, receiver)])
        update = add(node, 'if', '', [missing, add(node, 'nil'), update])
      end
      add(node, 'seq', '', [receiver, update])
    end

    def multi_write(node, child)
      rest = node.rest if node.rest.is_a?(Prism::SplatNode)
      targets = rest ? [*node.lefts, rest.expression, *node.rights] : node.lefts
      return opaque(node, child) unless targets.all? do |t|
        t.is_a?(Prism::LocalVariableTargetNode) || t.is_a?(Prism::InstanceVariableTargetNode) || t.is_a?(Prism::CallTargetNode)
      end

      # Ruby saves setter receivers first, evaluates all RHS expressions, then
      # assigns left to right. Even a swap must read the old values.
      steps = []
      receivers = targets.map do |t|
        next unless t.is_a?(Prism::CallTargetNode)
        steps << capture(t.receiver, emit(t.receiver, child))
        steps.last
      end
      rhs = node.value
      if !rest && rhs.is_a?(Prism::ArrayNode) && rhs.elements.none? { |e| e.is_a?(Prism::SplatNode) }
        values = rhs.elements.map { |e| capture(e, emit(e, child)) }
        steps.concat(values)
      else
        original = capture(rhs, emit(rhs, child))
        steps << original
        # Implicit to_ary can run user code. Its padded slots are unknown;
        # the value of the whole assignment is still the original RHS.
        tuple = capture(rhs, add(rhs, 'call', '<destructure>', [0, saved(rhs, original)]))
        steps << tuple
      end
      targets.each_with_index do |target, index|
        value = if values
                  values[index] ? saved(target, values[index]) : add(target, 'nil')
                elsif rest && index >= node.lefts.size
                  # Ruby pads short RHS tuples on the right *after* assigning
                  # the leading targets. A negative [] alone would reuse them.
                  position = index - node.lefts.size
                  args = [saved(target, tuple), add(target, 'int', node.lefts.size), add(target, 'int', node.rights.size)]
                  if position.zero?
                    add(target, 'call', '<rest>', args)
                  else
                    add(target, 'call', '<trailing>', [*args, add(target, 'int', position - 1)])
                  end
                else
                  add(target, 'call', :[], [saved(target, tuple), add(target, 'int', index)])
                end
        steps << case target
                 when Prism::CallTargetNode
                   add(target, 'call', "#{target.name.to_s.delete_suffix('=')}=", [saved(target, receivers[index]), value])
                 when Prism::InstanceVariableTargetNode then add(target, 'iset', target.name, [value])
                 else add(target, 'set', target.name, [value])
                 end
      end
      steps << (values ? add(rhs, 'array', '', values.map { |v| saved(rhs, v) }) : saved(rhs, original))
      add(node, 'seq', '', steps)
    end

    # Constant and literal hash patterns without captures. The receiver may
    # implement deconstruct_keys, so a shape test is not a pure hash lookup.
    def pattern_case(node, child)
      raise Unsupported, 'expression depth exceeds 192' if child + node.conditions.size >= 192
      supported = node.conditions.all? do |arm|
        pattern = arm.pattern
        next true if constant(pattern)
        next false unless pattern.is_a?(Prism::HashPatternNode) && !pattern.constant && !pattern.rest
        pattern.elements.all? do |pair|
          next false unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
          value = pair.value
          value.is_a?(Prism::IntegerNode) || value.is_a?(Prism::StringNode) || value.is_a?(Prism::SymbolNode) ||
            (value.is_a?(Prism::RangeNode) && [value.left, value.right].all? { |v| v.is_a?(Prism::IntegerNode) })
        end
      end
      return opaque(node, child) unless supported

      subject = capture(node.predicate, emit(node.predicate, child))
      arms = node.conditions.map do |arm|
        pattern = arm.pattern
        child += 1
        test = if pattern.is_a?(Prism::HashPatternNode)
                 pairs = pattern.elements.map { |pair| emit(pair, child) }
                 add(pattern, 'call', '<match-keys>', [saved(pattern, subject), add(pattern, 'hash', '', pairs)])
               else
                 add(pattern, 'call', :===, [emit(pattern, child), saved(pattern, subject)])
               end
        [arm, test, emit(arm.statements, child)]
      end
      branch = if node.else_clause
                 emit(node.else_clause, child)
               else
                 add(node, 'call', :raise, [0, add(node, 'const', 'NoMatchingPatternError')])
               end
      arms.reverse_each { |arm, test, body| branch = add(arm, 'if', '', [test, body, branch]) }
      add(node, 'seq', '', [subject, branch])
    end

    def case_expression(node, child)
      subject = capture(node.predicate, emit(node.predicate, child)) if node.predicate
      arms = node.conditions.map do |arm|
        # Multiple when tests short-circuit; a splatted collection is matched
        # element by element, never as a single Array#=== receiver.
        raise Unsupported, 'expression depth exceeds 192' if child + arm.conditions.size >= 192
        test = nil
        arm.conditions.each do |pattern|
          value = emit(pattern, child)
          if pattern.is_a?(Prism::SplatNode)
            args = [0, value]
            args << saved(pattern, subject) if subject
            value = add(pattern, 'call', '<when-splat>', args)
          elsif subject
            value = add(pattern, 'call', :===, [value, saved(pattern, subject)])
          end
          test = test ? add(pattern, 'or', '', [test, value]) : value
        end
        child += 1
        [arm, test, emit(arm.statements, child)]
      end
      branch = emit(node.else_clause, child)
      arms.reverse_each { |arm, test, body| branch = add(arm, 'if', '', [test, body, branch]) }
      subject ? add(node, 'seq', '', [subject, branch]) : branch
    end

    def call_args(receiver, arguments, block, child)
      args = [emit(receiver, child)]
      arguments&.arguments&.each { |arg| args << emit(arg, child) }
      args << emit(block, child) if block
      args
    end

    def emit(n, depth = 0)
      return 0 unless n
      raise Unsupported, 'expression depth exceeds 192' if depth >= 192
      child = depth + 1
      case n
      when Prism::StatementsNode
        add(n, 'seq', '', n.body.reject { |s| declaration?(s) }.map { |s| emit(s, child) })
      when Prism::ParenthesesNode then emit(n.body, child)
      when Prism::ElseNode, Prism::EnsureNode then emit(n.statements, child)
      when Prism::LocalVariableReadNode then add(n, 'read', n.name)
      when Prism::InstanceVariableReadNode, Prism::ClassVariableReadNode, Prism::GlobalVariableReadNode
        add(n, 'ivar', n.name)
      when Prism::NumberedReferenceReadNode then add(n, 'ivar', n.slice)
      when Prism::DefinedNode
        # A defined? probe does not evaluate its operand as a normal expression.
        # Dynamic receivers can have effects, and remain unsupported.
        if constant(n.value) || n.value.is_a?(Prism::InstanceVariableReadNode) || n.value.is_a?(Prism::ClassVariableReadNode)
          add(n, 'defined', constant(n.value) || n.value.name)
        else
          opaque(n, child)
        end
      when Prism::LocalVariableWriteNode then add(n, 'set', n.name, [emit(n.value, child)])
      when Prism::InstanceVariableWriteNode, Prism::ClassVariableWriteNode, Prism::ConstantWriteNode
        add(n, 'iset', n.name, [emit(n.value, child)])
      when Prism::ConstantPathWriteNode
        path = constant(n.target)
        path ? add(n, 'iset', path, [emit(n.value, child)]) : opaque(n, child)
      when Prism::ClassVariableOrWriteNode, Prism::ClassVariableAndWriteNode, Prism::ClassVariableOperatorWriteNode
        compound(n, add(n, 'ivar', n.name), child) { |v| add(n, 'iset', n.name, [v]) }
      when Prism::MatchWriteNode
        result = capture(n, emit(n.call, child))
        writes = n.targets.map do |target|
          add(target, 'set', target.name, [add(target, 'ivar', "$<#{target.name}>")])
        end
        add(n, 'seq', '', [result, *writes, saved(n, result)])
      when Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode
        compound(n, add(n, 'read', n.name), child) { |v| add(n, 'set', n.name, [v]) }
      when Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode
        compound(n, add(n, 'ivar', n.name), child) { |v| add(n, 'iset', n.name, [v]) }
      when Prism::CallOrWriteNode, Prism::CallAndWriteNode, Prism::CallOperatorWriteNode,
           Prism::IndexOrWriteNode, Prism::IndexAndWriteNode, Prism::IndexOperatorWriteNode
        compound_send(n, child)
      when Prism::MultiWriteNode then multi_write(n, child)
      when Prism::ConstantReadNode, Prism::ConstantPathNode
        path = constant(n)
        path ? add(n, 'const', path) : add(n, 'call', "<const:#{n.name}>", [emit(n.parent, child)])
      when Prism::IntegerNode then add(n, 'int', n.value)
      when Prism::FloatNode then add(n, 'float', n.value)
      when Prism::SourceLineNode then add(n, 'int', n.location.start_line)
      when Prism::SourceFileNode then add(n, 'str', literal_id(n.filepath))
      when Prism::StringNode then add(n, 'str', literal_id(n.unescaped))
      when Prism::SymbolNode
        name = n.unescaped.match?(/\A[[:word:]]+[!?=]?\z/) ? n.unescaped : "<#{literal_id(n.unescaped)}>"
        add(n, 'sym', name)
      when Prism::RegularExpressionNode then add(n, 'regexp', literal_id(n.slice))
      when Prism::InterpolatedRegularExpressionNode
        return opaque(n, child) if n.once?
        add(n, 'regexp', n.closing, n.parts.map { |p| emit(p, child) })
      when Prism::EmbeddedStatementsNode, Prism::EmbeddedVariableNode
        expr = n.is_a?(Prism::EmbeddedStatementsNode) ? n.statements : n.variable
        add(n, 'call', :to_s, [expr ? emit(expr, child) : add(n, 'nil')])
      when Prism::InterpolatedStringNode, Prism::InterpolatedSymbolNode
        add(n, n.is_a?(Prism::InterpolatedStringNode) ? 'dstr' : 'dsym', '', n.parts.map { |p| emit(p, child) })
      when Prism::XStringNode, Prism::InterpolatedXStringNode
        command = if n.is_a?(Prism::XStringNode)
                    add(n, 'str', literal_id(n.unescaped))
                  else
                    add(n, 'dstr', '', n.parts.map { |p| emit(p, child) })
                  end
        add(n, 'call', '<xstring>', [0, command])
      when Prism::RangeNode then add(n, 'range', n.operator, [emit(n.left, child), emit(n.right, child)])
      when Prism::NilNode then add(n, 'nil')
      when Prism::FalseNode then add(n, 'false')
      when Prism::TrueNode then add(n, 'true')
      when Prism::SelfNode then add(n, 'self')
      when Prism::ArrayNode, Prism::KeywordHashNode, Prism::HashNode
        add(n, n.is_a?(Prism::ArrayNode) ? 'array' : 'hash', '', n.elements.map { |e| emit(e, child) })
      when Prism::AssocNode then add(n, 'pair', '', [emit(n.key, child), emit(n.value, child)])
      when Prism::ImplicitNode then emit(n.value, child)
      when Prism::SplatNode, Prism::BlockArgumentNode
        kind = n.is_a?(Prism::SplatNode) ? 'splat' : 'blockarg'
        add(n, kind, '', n.expression ? [emit(n.expression, child)] : [])
      when Prism::AssocSplatNode then add(n, 'kwsplat', '', n.value ? [emit(n.value, child)] : [])
      when Prism::ForwardingArgumentsNode then add(n, 'forward', 'all')
      when Prism::ForwardingSuperNode
        args = [0, add(n, 'forward', n.block ? 'arguments' : 'all')]
        args << emit(n.block, child) if n.block
        add(n, 'call', '<super>', args)
      when Prism::SuperNode
        args = call_args(nil, n.arguments, n.block, child)
        args << add(n, 'forward', 'block') unless n.block || @nodes[args.last][:kind] == 'forward'
        add(n, 'call', '<super>', args)
      when Prism::YieldNode then add(n, 'call', '<yield>', call_args(nil, n.arguments, nil, child))
      when Prism::CallNode
        if n.name == :group_by && n.receiver.is_a?(Prism::CallNode) && n.receiver.name == :uniq && partition(n)
          @partitions.last.merge!(scope: @scope, method: @method)
        end
        add(n, n.safe_navigation? ? 'safe' : 'call', n.name, call_args(n.receiver, n.arguments, n.block, child))
      when Prism::BlockNode, Prism::LambdaNode
        params = n.parameters
        names = case params&.type
                when :block_parameters_node
                  params.parameters&.requireds&.map { |p| p.is_a?(Prism::RequiredParameterNode) ? p.name : '' }
                when :numbered_parameters_node then (1..params.maximum).map { |i| "_#{i}" }
                when :it_parameters_node then ['it']
                end
        add(n, n.is_a?(Prism::BlockNode) ? 'block' : 'lambda', names&.join(','), [emit(n.body, child)])
      when Prism::CaseNode then case_expression(n, child)
      when Prism::CaseMatchNode then pattern_case(n, child)
      when Prism::IfNode, Prism::UnlessNode
        negative = n.is_a?(Prism::UnlessNode)
        args = [emit(n.predicate, child), emit(n.statements, child), emit(negative ? n.else_clause : n.subsequent, child)]
        args[1], args[2] = args[2], args[1] if negative
        add(n, 'if', '', args)
      when Prism::AndNode, Prism::OrNode
        add(n, n.is_a?(Prism::AndNode) ? 'and' : 'or', '', [emit(n.left, child), emit(n.right, child)])
      when Prism::ReturnNode, Prism::NextNode, Prism::BreakNode
        args = n.arguments&.arguments || []
        add(n, n.type.to_s.delete_suffix('_node'), '', args.map { |a| emit(a, child) })
      when Prism::WhileNode, Prism::UntilNode
        return opaque(n, child) if n.begin_modifier?
        add(n, n.is_a?(Prism::WhileNode) ? 'while' : 'until', '', [emit(n.predicate, child), emit(n.statements, child)])
      when Prism::BeginNode
        add(n, 'begin', '', [n.statements, n.rescue_clause, n.else_clause, n.ensure_clause].map { |s| emit(s, child) })
      when Prism::RescueNode
        names = n.exceptions.map { |e| constant(e) || '?' }
        add(n, 'rescue', names.join(','), [emit(n.statements, child), emit(n.subsequent, child)])
      else
        # Implicit `it` was added in Ruby 3.4; older Prisms have no such class.
        n.type == :it_local_variable_read_node ? add(n, 'read', 'it') : opaque(n, child)
      end
    end

    def opaque(node, child)
      @opaque[node.type] = true
      nested = declaration?(node) || node.is_a?(Prism::LambdaNode)
      add(node, 'unknown', node.type, nested ? [] : node.compact_child_nodes.map { |c| emit(c, child) })
    end
  end
end
