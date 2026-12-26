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

    def initialize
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
      main = @pending.map { |unit| [unit, rewrite(unit, nil)] }
      main.each { |unit, code| append(unit, code) }
      { entry:, source: @source, locations: @locations }
    end

    private

    def reject(file, node, reason)
      raise Unsupported, "#{file}:#{node.location.start_line}: #{reason}"
    end

    def load_file(file, entry: false)
      return if @loaded[file]

      @loaded[file] = true
      result = Prism.parse_file(file)
      error = result.errors.first
      reject(file, error, error.message) if error
      comments = result.comments.to_h { |c| [c.location.start_line, c.location.slice] }
      result.value.statements.body.each do |node|
        if node.is_a?(Prism::CallNode) && !node.receiver && %i[require_relative include].include?(node.name)
          reject(file, node, 'directives must precede executable code') unless @pending.empty?
          directive(file, node, entry)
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
        !(node.is_a?(Prism::ClassNode) && node.superclass) && !@namespaces.key?(name.name)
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
      reject(file, node, 'unsupported method receiver') if node.receiver && (!owner || !node.receiver.is_a?(Prism::SelfNode))
      key = [owner, !!node.receiver, node.name]
      reject(file, node, "duplicate method #{node.name}") if @methods.key?(key)
      @methods[key] = Unit.new(file, node, comments)
    end

    def resolve(unit, call, scope)
      if call.receiver.is_a?(Prism::ConstantReadNode)
        return if %i[Array ARGV].include?(call.receiver.name)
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
      code = rewrite(unit, key[1] ? key[0] : nil, header)
      signature = unit.comments[node.location.start_line - 1]
      append(unit, code, signature&.start_with?('#:') ? signature : nil)
      name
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
        edits << [child.location.start_offset - base, child.message_loc.end_offset - base, name]
      end
      code = node.slice.b
      edits.sort_by(&:first).reverse_each { |start, finish, text| code[start...finish] = text }
      code.force_encoding(Encoding::UTF_8)
    end

    def append(unit, code, signature = nil)
      line = unit.node.location.start_line
      if signature
        @locations << { file: unit.file, line: line - 1 }
        @source << signature << "\n"
      end
      code.each_line.with_index { |_, offset| @locations << { file: unit.file, line: line + offset } }
      @source << code
      comment = unit.comments[unit.node.location.end_line]
      @source << ' ' << comment if comment&.start_with?('#:')
      @source << "\n"
    end
  end
end

begin
  puts JSON.generate(Hgb::Project.new.link(ARGV.fetch(0)))
rescue Hgb::Project::Unsupported, SystemCallError => e
  warn e.message
  exit 1
end
