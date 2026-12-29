# frozen_string_literal: true

require 'prism'

module Hgb
  class Unsupported < StandardError; end

  # Interpret only the enum projection of a single method, once per possible
  # input label. No Ruby from the project is loaded or evaluated.
  class Lifecycle
    def initialize(field, labels, methods, constants, rules)
      @field = field
      @labels = labels
      @methods = methods
      @constants = constants
      @inputs = rules.fetch(:inputs, {})
      @serialized = rules[:serialized]
      @initial_age = rules[:age]
      @helpers = []
      raise Unsupported, 'use --initial for the enum and --age for updated_at' if @inputs.key?(field) || @inputs.key?('updated_at')
    end

    def assumptions
      facts = []
      facts << 'serialized, clean record' if @serialized
      facts << "initial age=#{@initial_age}s, frozen clock" if @initial_age
      facts << "inputs=#{JSON.generate(@inputs)}" unless @inputs.empty?
      facts.join('; ')
    end

    def rows(actions)
      @labels.map do |state|
        actions.map do |action|
          original = transition(action, state, @initial_age)
          fresh = @initial_age&.positive? ? transition(action, state, 0) : original
          { original:, fresh: }
        end
      end
    end

    private

    def transition(action, initial, age)
      definition = @methods[action]
      raise Unsupported, "expected one instance method #{action}" unless definition&.one?

      method = definition.first
      reject(method) if method.parameters || !method.body.is_a?(Prism::StatementsNode)
      @state = @persisted = initial
      @age = age
      @line = method.location.start_line
      first, *rest = method.body.body
      if first.is_a?(Prism::CallNode) && first.name == :with_lock
        reject(first) unless @serialized && bare_call?(first) && first.block.is_a?(Prism::BlockNode) &&
                             !first.block.parameters && first.block.body.is_a?(Prism::StatementsNode)
        unless rest.empty?
          reload = rest.first
          reject(reload) unless rest.one? && reload.is_a?(Prism::CallNode) && reload.name == :reload &&
                                bare_call?(reload) && !reload.block
        end
        completed = catch(:return) { execute(first.block.body); true }
        reject(first) unless completed
      else
        catch(:return) { execute(method.body) }
      end
      reject(method) if (@serialized || @initial_age) && @persisted != @state
      { destination: @labels.index(@state), line: @line, refreshed: @age == 0 && @initial_age.positive? }
    end

    def bare_call?(node)
      self_call?(node) && !node.arguments && !node.safe_navigation? && !@methods.key?(node.name.to_s)
    end

    def reject(node)
      raise Unsupported, "line #{node.location.start_line}: unsupported #{node.slice.lines.first.strip[0, 100]}"
    end

    def branch(node)
      condition = predicate(node.predicate)
      if node.is_a?(Prism::UnlessNode)
        condition ? node.else_clause : node.statements
      else
        condition ? node.statements : node.subsequent
      end
    end

    def predicate(node)
      case node
      when Prism::OrNode then predicate(node.left) || predicate(node.right)
      when Prism::AndNode then predicate(node.left) && predicate(node.right)
      when Prism::ParenthesesNode then predicate(single(node.body))
      when Prism::TrueNode then true
      when Prism::FalseNode then false
      when Prism::CallNode
        reject(node) if node.block || node.safe_navigation?
        return comparison(node) if node.arguments
        return !predicate(node.receiver) if node.name == :! && node.receiver
        if node.name == :blank? && node.receiver
          v = scalar(node.receiver)
          return v.nil? || v.match?(/\A[[:space:]]*\z/)
        end

        name = node.name.to_s
        reject(node) unless self_call?(node) && name.end_with?('?')
        return helper(node, name) if @methods.key?(name)
        label = name.delete_suffix('?')
        reject(node) unless @labels.include?(label)
        @state == label
      else reject(node)
      end
    end

    def helper(node, name)
      definitions = @methods.fetch(name)
      reject(node) unless definitions.one? && !definitions.first.parameters && !@helpers.include?(name)
      body = definitions.first.body || reject(node)
      @helpers.push(name)
      result = predicate(single(body))
      @helpers.pop
      result
    end

    def scalar(node)
      case node
      when Prism::StringNode then node.unescaped
      when Prism::NilNode then nil
      when Prism::CallNode
        reject(node) unless bare_call?(node) && !node.block
        return @state if node.name.to_s == @field
        @inputs.fetch(node.name.to_s) { reject(node) }
      else reject(node)
      end
    end

    def constant(node)
      reject(node) unless node.is_a?(Prism::ConstantReadNode)
      definitions = @constants[node.name]
      reject(node) unless definitions&.one?
      definitions.first.value
    end

    def comparison(node)
      args = node.arguments.arguments
      reject(node) unless node.receiver && args.one?
      lhs = node.receiver
      rhs = args.first
      case node.name
      when :== then scalar(lhs) == scalar(rhs)
      when :!= then scalar(lhs) != scalar(rhs)
      when :include?
        array = constant(lhs)
        if array.is_a?(Prism::CallNode) && array.name == :freeze && !array.arguments && !array.block
          array = array.receiver
        end
        reject(node) unless array.is_a?(Prism::ArrayNode) && array.elements.all?(Prism::StringNode)
        item = scalar(rhs)
        array.elements.any? { |v| v.unescaped == item }
      when :<=, :<, :>=, :>
        reject(node) unless @age && lhs.is_a?(Prism::CallNode) && lhs.name == :updated_at && bare_call?(lhs) && !lhs.block
        # Compare relative timestamps at a frozen "now", not wall time.
        (-@age).public_send(node.name, -duration_seconds(rhs))
      else reject(node)
      end
    end

    def duration_seconds(node)
      reject(node) unless node.is_a?(Prism::CallNode) && node.name == :ago && node.receiver &&
                          !node.arguments && !node.block && !node.safe_navigation?
      duration = constant(node.receiver)
      reject(node) unless duration.is_a?(Prism::CallNode) && duration.receiver.is_a?(Prism::IntegerNode) &&
                          !duration.arguments && !duration.block
      scale = { seconds: 1, minutes: 60, hours: 3600 }.fetch(duration.name) { reject(node) }
      duration.receiver.value * scale
    end

    def single(node)
      reject(node) unless node.is_a?(Prism::StatementsNode) && node.body.one?
      node.body.first
    end

    def value(node)
      case node
      when Prism::SymbolNode, Prism::StringNode then node.unescaped
      when Prism::IfNode, Prism::UnlessNode
        selected = branch(node) || reject(node)
        value(selected)
      when Prism::ElseNode then value(node.statements || reject(node))
      when Prism::StatementsNode then value(single(node))
      else reject(node)
      end
    end

    def execute(node)
      case node
      when Prism::StatementsNode then node.body.each { |statement| execute(statement) }
      when Prism::IfNode, Prism::UnlessNode then execute(branch(node))
      when Prism::ElseNode then execute(node.statements)
      when Prism::ReturnNode
        node.arguments&.arguments&.each { |arg| execute(arg) }
        throw :return
      when Prism::CallNode then call(node)
      when nil, Prism::TrueNode, Prism::FalseNode, Prism::NilNode, Prism::SymbolNode, Prism::StringNode then nil
      else reject(node)
      end
    end

    def self_call?(node)
      node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
    end

    # Non-enum timestamp writes don't affect this projection. Never drop
    # arbitrary RHS expressions: they may themselves change the enum.
    def update_label(hash)
      reject(hash) unless hash.is_a?(Prism::KeywordHashNode) || hash.is_a?(Prism::HashNode)
      label = nil
      hash.elements.each do |pair|
        reject(pair) unless pair.is_a?(Prism::AssocNode)
        key = value(pair.key)
        if key == @field
          reject(pair) if label
          label = value(pair.value)
        else
          rhs = pair.value
          reject(pair) unless key.end_with?('_at') && !@inputs.key?(key) && !@methods.key?("#{key}=") && rhs.is_a?(Prism::CallNode) &&
                              rhs.name == :current && rhs.receiver.is_a?(Prism::ConstantReadNode) &&
                              rhs.receiver.name == :Time && !rhs.arguments && !rhs.block
        end
      end
      # A second column might be dirty even when the enum is unchanged.
      reject(hash) if @age&.positive? && label == @persisted && hash.elements.size > 1
      label
    end

    def persist
      @age = 0 if @age && @persisted != @state
      @persisted = @state
    end

    def call(node)
      name = node.name.to_s
      reject(node) unless self_call?(node) && !node.block && !node.safe_navigation? && !@methods.key?(name)
      args = node.arguments&.arguments || []
      return persist if %w[save save!].include?(name) && args.empty?

      if name == "#{@field}=" && args.one?
        label = value(args.first)
      elsif %w[update update!].include?(name) && args.one?
        label = update_label(args.first)
      elsif name.end_with?('!') && args.empty?
        label = name.delete_suffix('!')
      end
      reject(node) unless @labels.include?(label)
      @state = label
      persist unless name == "#{@field}="
      @line = node.location.start_line
    end
  end
end
