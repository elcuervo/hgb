# frozen_string_literal: true

require 'json'
require 'prism'

module Hgb
  # Resolve only explicit, static Ruby dependencies. Never load application code
  # in the compiler. The reachable method bodies still go through Blood's type
  # checker and emitter, not a Ruby evaluator.
  class Project
    class Unsupported < StandardError; end

    Unit = Data.define(:file, :node, :comments)

    def initialize(snippets: false)
      @snippets = snippets
      @edits = []
      harness = ENV['HGB_HARNESS']
      raise Unsupported, 'HGB_HARNESS must be once or unset' if harness && harness != 'once'
      @once = harness == 'once'
      @ivars = {}
      @constants = {}
      @loaded = {}
      @namespaces = {}
      @methods = {}
      @included = []
      @linked = {}
      @pending = []
      @source = +''
      @locations = []
    end

    def link(path)
      entry = File.realpath(File.directory?(path) ? File.join(path, 'main.rb') : path)
      load_file(entry, entry: true)
      main = @pending.map { |unit| rewrite(unit, nil) }
      raise Unsupported, "#{entry}: expected a top-level run_benchmark block" if @once && !@benchmark
      main.each { |unit| append(*unit) }
      methods = @linked.map do |key, symbol|
        owner, singleton, method = key
        unit = @methods.fetch(key)
        name = owner ? "#{owner}#{singleton ? '.' : '#'}#{method}" : method.to_s
        { symbol:, name:, file: @loaded.fetch(unit.file), line: unit.node.location.start_line }
      end
      { entry:, source: @source, origins: { files: @loaded.keys, methods:, locations: @locations, edits: @edits } }
    end

    private

    def reject(file, node, reason)
      raise Unsupported, "#{file}:#{node.location.start_line}: #{reason}"
    end

    def load_file(file, entry: false)
      return if @loaded[file]

      # Intern canonical paths once, including files with no linked methods.
      @loaded[file] = @loaded.size
      result = Prism.parse_file(file)
      error = result.errors.first
      reject(file, error, error.message) if error
      comments = result.comments.to_h { |c| [c.location.start_line, c.location.slice] }
      load_statements(file, result.value.statements.body, comments, entry)
    end

    # The once harness is already defined, just as with ruby -r.../once.rb.
    # Only these two predicates are static. The selected arm must still obey
    # the ordinary project rules; never resolve ENV, glob, or run a loader.
    def load_branch(node)
      return unless node.is_a?(Prism::IfNode) || node.is_a?(Prism::UnlessNode)

      case node.predicate
      in Prism::DefinedNode[value: Prism::CallNode[receiver: nil, name: :run_benchmark, arguments: nil, block: nil]]
        condition = true
      in Prism::CallNode[receiver: Prism::ConstantReadNode[name: :RUBY_ENGINE], name: :==, block: nil,
                         arguments: Prism::ArgumentsNode[arguments: [Prism::StringNode[unescaped: engine]]]]
        condition = engine == 'ruby'
      else
        return
      end
      if node.is_a?(Prism::UnlessNode)
        return node.statements&.body || [] unless condition
        other = node.else_clause
      else
        return node.statements&.body || [] if condition
        other = node.subsequent
        return [other] if other.is_a?(Prism::IfNode)
      end
      other&.statements&.body || []
    end

    def load_statements(file, nodes, comments, entry)
      nodes.each do |node|
        if @once && @pending.empty? && (branch = load_branch(node))
          load_statements(file, branch, comments, entry)
        elsif node.is_a?(Prism::CallNode) && !node.receiver && %i[require_relative include].include?(node.name)
          reject(file, node, 'directives must precede executable code') unless @pending.empty?
          directive(file, node, entry)
        elsif entry && node.is_a?(Prism::ConstantWriteNode)
          reject(file, node, 'constants must precede executable code') unless @pending.empty?
          reject(file, node, "reserved or duplicate constant #{node.name}") if
            %i[Array ARGV RUBY_ENGINE].include?(node.name) || @namespaces.key?(node.name) || @constants.key?(node.name)
          # Keep initializers in source order before any linked methods. Blood
          # checks that these are integer expressions; do not evaluate them.
          @constants[node.name] = true
          append(Unit.new(file, node, comments), node.slice)
        elsif node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::ClassNode) || node.is_a?(Prism::DefNode)
          reject(file, node, 'definitions must precede executable code') unless @pending.empty?
          declaration(file, node, comments)
        elsif entry
          @pending << Unit.new(file, node, comments)
        else
          reject(file, node, 'required files may contain only declarations and literal require_relative directives')
        end
      end
    end

    def directive(file, node, entry)
      args = node.arguments&.arguments
      reject(file, node, 'expected one static argument') unless args&.one? && !node.block
      arg = args.first
      if node.name == :require_relative
        reject(file, node, 'expected literal require_relative path') unless arg.is_a?(Prism::StringNode)
        path = File.expand_path(arg.unescaped, File.dirname(file))
        path += '.rb' unless path.end_with?('.rb')
        load_file(File.realpath(path))
      else
        reject(file, node, 'expected a loaded module in the entry file') unless entry && arg.is_a?(Prism::ConstantReadNode) && @namespaces[arg.name] == :module
        @included << arg.name unless @included.include?(arg.name)
      end
    rescue SystemCallError, ArgumentError => e
      reject(file, node, e.message)
    end

    def declaration(file, node, comments)
      return register(file, node, comments, nil) if node.is_a?(Prism::DefNode)

      name = node.constant_path
      reject(file, node, 'expected a simple module or class without inheritance') unless name.is_a?(Prism::ConstantReadNode) &&
        !(node.is_a?(Prism::ClassNode) && node.superclass) && !@namespaces.key?(name.name) &&
        !@constants.key?(name.name) && !(@once && name.name == :RUBY_ENGINE)
      @namespaces[name.name] = node.is_a?(Prism::ModuleNode) ? :module : :class
      return unless node.body
      reject(file, node, 'unsupported namespace body') unless node.body.is_a?(Prism::StatementsNode)
      node.body.body.each do |child|
        next if child.is_a?(Prism::CallNode) && %w[private public protected].include?(child.slice) && node.is_a?(Prism::ModuleNode)
        reject(file, child, 'unsupported namespace statement') unless child.is_a?(Prism::DefNode)
        register(file, child, comments, name.name)
      end
    end

    def register(file, node, comments, owner)
      reject(file, node, 'cannot redefine the once harness') if @once && node.name == :run_benchmark
      reject(file, node, 'unsupported method receiver') if node.receiver && (!owner || !node.receiver.is_a?(Prism::SelfNode))
      key = [owner, !!node.receiver, node.name]
      reject(file, node, "duplicate method #{node.name}") if @methods.key?(key)
      @methods[key] = Unit.new(file, node, comments)
    end

    def resolve(unit, call, scope)
      if call.receiver.is_a?(Prism::ConstantReadNode)
        return if %i[Array ARGV].include?(call.receiver.name) || @constants.key?(call.receiver.name)
        key = [call.receiver.name, true, call.name]
        reject(unit.file, call, "unknown class method #{call.receiver.name}.#{call.name}") unless @methods.key?(key)
        return key
      end
      return if call.receiver
      if scope
        key = [scope, true, call.name]
        return key if @methods.key?(key)
      end
      owners = scope ? [nil] : [nil, *@included]
      keys = owners.map { |owner| [owner, false, call.name] }.select { |k| @methods.key?(k) }
      reject(unit.file, call, "ambiguous method #{call.name}") if keys.size > 1
      keys.first
    end

    def link_method(key)
      return @linked[key] if @linked.key?(key)
      unit = @methods.fetch(key)
      node = unit.node
      reject(unit.file, node, 'unsupported method parameters') if node.parameters &&
        node.parameters.compact_child_nodes.any? { |n| !n.is_a?(Prism::RequiredParameterNode) }
      name = @linked[key] = "hgb_link_#{@linked.size}"
      params = node.parameters&.slice || ''
      reject(unit.file, node, 'expected a multiline method') if !node.body || node.body.location.start_line == node.location.start_line
      header = "def #{name}(#{params})"
      signature = unit.comments[node.location.start_line - 1]
      append(*rewrite(unit, key[1] ? key[0] : nil, header), signature&.start_with?('#:') ? signature : nil)
      name
    end

    # Preserve block scope and captures. Replacing only the send keeps every
    # statement (including setup, warmups and assertions) on its original line.
    def benchmark_edit(unit, call)
      block = call.block
      args = call.arguments&.arguments
      reject(unit.file, call, 'expected top-level run_benchmark(integer) with a parameterless block') unless
        call.equal?(unit.node) && !call.receiver && args&.one? && args.first.is_a?(Prism::IntegerNode) &&
        block.is_a?(Prism::BlockNode) && !block.parameters && block.location.start_line == call.location.start_line
      @benchmark = true
      [0, block.location.start_offset - call.location.start_offset, '1.times ']
    end

    # Entry-file instance variables live on main. They can share a local slot
    # across blocks only if initialized unconditionally before their first use.
    def harness_edit(unit, child, base)
      case child
      when Prism::InstanceVariableReadNode, Prism::InstanceVariableWriteNode, Prism::InstanceVariableOperatorWriteNode
        unless @ivars.key?(child.name) || (child.equal?(unit.node) && child.is_a?(Prism::InstanceVariableWriteNode))
          reject(unit.file, child, 'initialize instance variable at top level before use')
        end
        loc = child.is_a?(Prism::InstanceVariableReadNode) ? child.location : child.name_loc
        [loc.start_offset - base, loc.end_offset - base, "hgb_ivar_#{child.name.to_s.delete_prefix('@')}"]
      when Prism::EmbeddedVariableNode
        reject(unit.file, child, 'expected braced interpolation')
      else
        reject(unit.file, child, 'reserved harness local') if child.respond_to?(:name) && child.name&.start_with?('hgb_ivar_')
        benchmark_edit(unit, child) if child.is_a?(Prism::CallNode) && child.name == :run_benchmark
      end
    end

    def rewrite(unit, scope, header = nil)
      node = unit.node
      base = node.location.start_offset
      edits = []
      if header
        line_end = node.slice.b.index("\n")
        edits << [0, line_end, header]
      end
      stack = [header ? node.body : node]
      until stack.empty?
        child = stack.pop
        stack.concat(child.compact_child_nodes)
        if @once && !header && (edit = harness_edit(unit, child, base))
          edits << edit
          next
        end
        next unless child.is_a?(Prism::CallNode)
        key = resolve(unit, child, scope)
        unless key
          reject(unit.file, child, 'unresolved method') if !child.receiver && child.name.to_s.start_with?('hgb_link_')
          next
        end
        reject(unit.file, child, 'unsupported call form') if child.block || child.safe_navigation? || !child.message_loc ||
          (child.arguments && !child.opening_loc)
        name = link_method(key)
        name += '()' unless child.opening_loc
        start = child.location.start_offset - base
        # A qualified call can break across lines after the dot. Preserve
        # those lines even though the linked call has no receiver.
        if child.location.start_line != child.message_loc.start_line
          prefix = child.location.slice.b.byteslice(0, child.message_loc.start_offset - child.location.start_offset)
          prefix.each_line do |part|
            break unless part.end_with?("\n")
            edits << [start, start + part.bytesize - 1, '\\']
            start += part.bytesize
          end
        end
        edits << [start, child.message_loc.end_offset - base, name]
      end
      @ivars[node.name] = true if @once && node.is_a?(Prism::InstanceVariableWriteNode)
      code = node.slice.b
      edits.sort_by!(&:first)
      edits.reverse_each { |start, finish, text| code[start...finish] = text }
      [unit, code.force_encoding(Encoding::UTF_8), @snippets ? edits : nil]
    end

    def append(unit, code, edits = nil, signature = nil)
      file = @loaded.fetch(unit.file)
      line = unit.node.location.start_line
      if signature
        @locations << { file:, line: line - 1 }
        @source << signature << "\n"
      end
      # Record only changed bytes, from the same parse as the linked text.
      # A dependency may be emitted before its caller, so rebase at append.
      if edits && !edits.empty?
        original = unit.node.slice
        base = @source.bytesize
        edits.each do |start, finish, text|
          @edits << { start: base + start, end: base + start + text.bytesize, original: original.byteslice(start...finish) }
          base += text.bytesize - (finish - start)
        end
      end
      code.each_line.with_index { |_, offset| @locations << { file:, line: line + offset } }
      @source << code
      comment = unit.comments[unit.node.location.end_line]
      @source << ' ' << comment if comment&.start_with?('#:')
      @source << "\n"
    end
  end
end

begin
  puts JSON.generate(Hgb::Project.new(snippets: ARGV[1] == '--snippets').link(ARGV.fetch(0)))
rescue Hgb::Project::Unsupported, SystemCallError => e
  warn e.message
  exit 1
end
