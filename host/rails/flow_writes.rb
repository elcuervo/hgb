# frozen_string_literal: true

module Hgb
  # Extract syntax, not verdicts. Only join methods defined in the same body.
  # Do not send application values, conditions or handler arguments to Blood.
  class FlowWrites
    def initialize(file, sites, scope: '', singleton: false)
      @file = file
      @sites = sites
      @scope = scope
      @singleton = singleton
      @locked_at = {}
    end

    def collect(definitions)
      definitions.select { |m| !m.receiver || m.receiver.is_a?(Prism::SelfNode) }.group_by { |m| !m.receiver }.each_value do |methods|
        @methods = methods.to_h { |m| [m.name, m] }
        methods.each do |method|
          next unless method.body
          @method = @singleton || method.receiver ? "self.#{method.name}" : method.name
          walk(method.body)
        end
      end
    end

    private

    def call?(node, name)
      node.is_a?(Prism::CallNode) && node.name == name && !node.safe_navigation?
    end

    def receiver(node)
      case node
      when nil, Prism::SelfNode then :self
      when Prism::LocalVariableReadNode then node.name
      end
    end

    def keywords(call)
      return {} unless call.is_a?(Prism::CallNode) && !call.safe_navigation? && !call.block &&
                       %i[update update! update_columns].include?(call.name)
      args = call.arguments&.arguments
      return {} unless args&.one? && args.first.is_a?(Prism::KeywordHashNode)
      args.first.elements.to_h do |pair|
        return {} unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
        [pair.key.unescaped.to_sym, pair.value]
      end
    end

    def field?(node, target, field)
      call?(node, field) && !node.arguments && !node.block && receiver(node.receiver) == target
    end

    def unit_possible?(delta)
      delta.is_a?(Prism::LocalVariableReadNode) || (delta.is_a?(Prism::IntegerNode) && delta.value == 1)
    end

    # Also recognize one local helper of the form `def count(r) = r.n || 0`.
    def snapshot?(value, target, field)
      return false unless target
      if value.is_a?(Prism::CallOperatorWriteNode)
        return value.binary_operator == :+ && unit_possible?(value.value) && value.read_name == field && receiver(value.receiver) == target
      end
      return false unless call?(value, :+) && unit_possible?(value.arguments&.arguments&.first)
      read = value.receiver
      return true if field?(read, target, field)
      return false unless read.is_a?(Prism::CallNode) && !read.receiver && !read.block &&
                          read.arguments&.arguments&.one? && receiver(read.arguments.arguments.first) == target
      helper = @methods[read.name]
      return false unless helper&.parameters&.requireds&.one? && helper.body.is_a?(Prism::StatementsNode) && helper.body.body.one?
      expr = helper.body.body.first
      expr = expr.left if expr.is_a?(Prism::OrNode) && expr.right.is_a?(Prism::IntegerNode) && expr.right.value.zero?
      param = helper.parameters.requireds.first
      param.is_a?(Prism::RequiredParameterNode) && field?(expr, param.name, field)
    end

    def site(kind, field, node, read: node, guard: 0, success: 0, strict: false)
      return unless field.to_s.match?(/\A[a-z_]\w*\z/)
      @sites << { file: @file, scope: @scope, method: @method, kind:, field:, line: node.message_loc.start_line,
                  read: read.message_loc.start_line, guard:, success:, strict: }
    end

    # Only an immediately preceding, unconditional row acquisition inside
    # the same transaction protects this read. A transaction alone does not.
    def transaction_locks(node)
      body = node.block.body
      return unless body.is_a?(Prism::StatementsNode)

      body.body.each_cons(2) do |claim, write|
        if call?(claim, :lock!) && !claim.arguments && !claim.block
          target = receiver(claim.receiver)
        elsif claim.is_a?(Prism::LocalVariableWriteNode) && call?(claim.value, :find) &&
              call?(claim.value.receiver, :lock) && !claim.value.receiver.arguments
          target = claim.name
        end
        @locked_at[write] = target if target
      end
    end

    def walk(node)
      case node
      when Prism::DefNode, Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode, Prism::LambdaNode then return
      when Prism::StatementsNode
        node.body.each_cons(2) do |write, save|
          next unless (call?(save, :save) || call?(save, :save!)) && write.is_a?(Prism::CallNode) && write.attribute_write?
          target = receiver(save.receiver)
          field = write.name.to_s.delete_suffix('=').to_sym
          if @locked_at[write] != target && receiver(write.receiver) == target && snapshot?(write.arguments&.arguments&.first, target, field)
            site('snapshot', field, save, read: write)
          end
        end
        lease(node.body) if node.body.last.is_a?(Prism::BeginNode) && node.body.last.rescue_clause
      when Prism::CallNode
        return if node.name == :with_lock
        transaction_locks(node) if call?(node, :transaction) && node.block.is_a?(Prism::BlockNode)
        if call?(node, :increment_counter) && (node.receiver.is_a?(Prism::ConstantReadNode) || node.receiver.is_a?(Prism::ConstantPathNode))
          args = node.arguments&.arguments
          site('atomic', args.first.unescaped, node) if args&.size == 2 && args.first.is_a?(Prism::SymbolNode)
        end
        keywords(node).each do |field, value|
          target = receiver(node.receiver)
          site('snapshot', field, node) if @locked_at[node] != target && snapshot?(value, target, field)
        end
      end
      node.compact_child_nodes.each { |child| walk(child) }
    end

    # A helper returns the record it claimed under a row lock. A timestamp
    # comparison rejects recent claims; the caller later clears the timestamp
    # on both a completion and a rescue path, outside that lock.
    def lease(body)
      assignment = body.first
      return unless assignment.is_a?(Prism::LocalVariableWriteNode) && assignment.value.is_a?(Prism::CallNode) && !assignment.value.receiver
      helper = @methods[assignment.value.name]
      return unless helper&.body
      statements = helper.body.is_a?(Prism::BeginNode) ? helper.body.statements : helper.body
      return unless statements.is_a?(Prism::StatementsNode)
      lock, result = statements.body.last(2)
      return unless call?(lock, :with_lock) && result.is_a?(Prism::LocalVariableReadNode) &&
                    receiver(lock.receiver) == result.name && lock.block.is_a?(Prism::BlockNode) && lock.block.body.is_a?(Prism::StatementsNode)
      actions = lock.block.body.body
      claim = actions.last
      keywords(claim).each do |field, stamp|
        next unless receiver(claim.receiver) == result.name && clock?(stamp)
        actions.grep(Prism::IfNode).each do |test|
          next unless call?(test.statements&.body&.first, :raise)
          comparison = test.predicate
          comparison = comparison.right if comparison.is_a?(Prism::AndNode)
          next unless (call?(comparison, :>) || call?(comparison, :>=)) && field?(comparison.receiver, result.name, field) &&
                      call?(comparison.arguments&.arguments&.first, :ago)
          settlements(body.last, assignment.name, field, claim, comparison)
        end
      end
    end

    def clock?(node)
      (call?(node, :current) || call?(node, :now)) && node.receiver.is_a?(Prism::ConstantReadNode) && node.receiver.name == :Time
    end

    def settlements(block, target, field, claim, comparison)
      return unless block.statements && !block.breadth_first_search { |n| n.is_a?(Prism::LocalVariableWriteNode) && n.name == target }
      success = block.statements.breadth_first_search do |n|
        attrs = keywords(n)
        attrs[field].is_a?(Prism::NilNode) && receiver(n.receiver) == target && attrs.values.any? { |v| clock?(v) }
      end
      return unless success
      clause = block.rescue_clause
      while clause
        failure = clause.statements&.body&.first
        attrs = keywords(failure)
        if attrs[field].is_a?(Prism::NilNode) && receiver(failure.receiver) == target
          keywords(success).each do |key, value|
            next unless value.is_a?(Prism::SymbolNode) && attrs[key].is_a?(Prism::SymbolNode) && value.unescaped != attrs[key].unescaped
            site('lease', key, failure, read: claim, guard: comparison.message_loc.start_line,
                 success: success.message_loc.start_line, strict: comparison.name == :>)
          end
        end
        clause = clause.subsequent
      end
    end
  end
end
