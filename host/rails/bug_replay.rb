# frozen_string_literal: true

require 'json'
require 'prism'

# Opt-in, trusted inputs only. Do not load the app, its gems or initializers.
# Run only small, straight-line Ruby methods in a fresh anonymous class. A
# replay of an isolated operator/model is NOT a reproduction in source.
module Hgb
  class BugReplay
    EXPRESSIONS = %i[statements_node arguments_node local_variable_read_node local_variable_write_node
                     parentheses_node if_node unless_node else_node and_node or_node return_node
                     integer_node nil_node true_node false_node array_node string_node].freeze
    MESSAGES = %i[+ - / % -@ +@ == != < > <= >= ! nil? zero? positive? negative? [] length size
                  empty? split first last delete downcase upcase strip].freeze

    def initialize(report)
      @report = report
      @trees = {}
    end

    def run
      @report.fetch('findings').each_with_index.filter_map do |finding, index|
        next if finding.fetch('replay').empty?
        @case = finding
        @line = finding.fetch('line')
        @inputs = finding.fetch('inputs')
        base = @report.fetch(finding.fetch('revision') == 'removed' ? 'before' : 'base')
        @path = File.directory?(base) ? File.join(base, finding.fetch('file')) : base
        evidence = source_result
        source = !evidence.nil?
        evidence ||= model_result
        { index:, source:, confirmed: !evidence.nil?, evidence: evidence || 'CRuby did not confirm this witness' }
      end
    end

    private

    def tree
      @trees[@path] ||= Prism.parse_file(@path).value
    end

    def simple?(node)
      return false unless node
      if node.is_a?(Prism::CallNode)
        return false unless node.receiver && MESSAGES.include?(node.name) && !node.block
      elsif !EXPRESSIONS.include?(node.type)
        return false
      end
      node.compact_child_nodes.all? { |child| simple?(child) }
    end

    def isolated(path, name, line)
      tree = @trees[path] ||= Prism.parse_file(path).value
      method = tree.breadth_first_search do |n|
        n.is_a?(Prism::DefNode) && n.name.to_s == name && (!line || line.between?(n.location.start_line, n.location.end_line))
      end
      return unless method && !method.receiver && method.location.length <= 4096 && simple?(method.body)
      params = method.parameters&.compact_child_nodes || []
      return unless params.size <= 3 && params.all? { |p| p.is_a?(Prism::RequiredParameterNode) }
      return unless name.match?(/\A[a-z_]\w*[!?]?\z/)

      target = Class.new
      target.class_eval(method.slice, path, method.location.start_line)
      target.instance_method(name).bind(target.allocate)
    end

    def source_result
      return partition_result if @case['replay'] == 'partition'
      return unless %w[division index split paired-division].include?(@case['replay'])
      name = @case.fetch('method').delete_prefix('self.')
      call = isolated(@path, name, @line)
      return unless call
      if @case['replay'] == 'paired-division'
        base = @report.fetch('before')
        path = File.directory?(base) ? File.join(base, @case.fetch('file')) : base
        old = isolated(path, name, nil)
        return unless old && old.arity == call.arity && old.arity == @inputs.size
        begin
          old.call(*@inputs)
        rescue ZeroDivisionError, NoMethodError, ArgumentError, TypeError, IndexError
          return
        end
        begin
          call.call(*@inputs)
        rescue ZeroDivisionError => e
          return "CRuby isolated methods: same arguments returned before and raised ZeroDivisionError at L#{@line} now" if e.backtrace_locations.first.lineno == @line
        end
        return
      end
      values = @case['replay'] == 'split' ? ['', '/'] : ([0, 1, -1] + @inputs).uniq
      values.repeated_permutation(call.arity) do |args|
        begin
          call.call(*args)
        rescue ZeroDivisionError, NoMethodError => e
          next unless e.backtrace_locations.first.lineno == @line
          next unless @case['replay'] == 'division' ? e.is_a?(ZeroDivisionError) : e.is_a?(NoMethodError) && e.receiver.nil?
          return "CRuby isolated method: #{name}(#{args.map(&:inspect).join(', ')}) raised #{e.class} at L#{@line}"
        rescue ArgumentError, TypeError, IndexError
          # A generated candidate did not meet this method's input contract.
          next
        end
      end
      nil
    end

    # Only the two explicit tuple projections accepted by Flow#selectors.
    # The relation's input is generated; the Ruby block bodies are original.
    def partition_result
      site = tree.breadth_first_search do |n|
        n.is_a?(Prism::CallNode) && n.name == :group_by && n.receiver.is_a?(Prism::CallNode) &&
          n.receiver.name == :uniq && n.receiver.message_loc.start_line == @line
      end
      return unless site
      blocks = [site.receiver, site].map do |call|
        block = call.block
        return unless block.is_a?(Prism::BlockNode) && block.parameters.is_a?(Prism::BlockParametersNode)
        return unless block.parameters.parameters&.compact_child_nodes&.all? { |p| p.is_a?(Prism::RequiredParameterNode) }
        return if block.body.breadth_first_search { |n| !%i[statements_node array_node local_variable_read_node integer_node string_node symbol_node arguments_node].include?(n.type) && !(n.is_a?(Prism::CallNode) && n.name == :[] && n.receiver) }
        Class.new.class_eval("proc #{block.slice}", @path, block.location.start_line)
      end
      group, *ids = @inputs
      rows = ids.map { |id| Array.new(32) { Hash.new(7) }.tap { |row| row[group] = id } }
      return unless rows.group_by(&blocks.last).size == 2 && rows.uniq(&blocks.first).group_by(&blocks.last).size == 1
      'CRuby isolated source blocks: 2 groups before uniq, 1 after; equal payloads, different group IDs'
    end

    def cleanup
      raise IOError
    ensure
      return nil
    end

    def model_result
      first, *rest = @inputs
      observation = case @case['replay']
                    when 'division'
                      begin
                        first / rest.first
                        nil
                      rescue ZeroDivisionError
                        'integer division raised ZeroDivisionError'
                      end
                    when 'index'
                      'array read returned nil' if first.between?(0, 128) && Array.new(first, 1)[rest.first].nil?
                    when 'membership', 'duplicates'
                      return unless first.between?(1, 128) && rest.size == first
                      existing = (1..first).to_a
                      if @case['replay'] == 'membership'
                        'equal sizes, but a lookup returned nil' if rest.any? { |id| existing.detect { |row| row == id }.nil? }
                      elsif rest.uniq.size < first && (rest - existing).empty?
                        'equal sizes, but duplicate IDs omit a row'
                      end
                    when 'split'
                      'empty string split produced no first or last element' if ''.split('/').empty?
                    when 'ensure'
                      'return in ensure hid IOError and selected the fallback' if (cleanup || :fallback) == :fallback
                    when 'snapshot'
                      writes = rest.map { |delta| first + delta }
                      'two writes from one snapshot left 1 instead of 2' if writes.last == 1 && first + rest.sum == 2
                    end
      "CRuby reduced model only: #{observation}" if observation
    end
  end
end

abort 'CRuby required for witness replay' unless RUBY_ENGINE == 'ruby'
report = JSON.parse(File.read(ARGV.fetch(0), encoding: 'UTF-8'))
%w[base before].each { |key| report[key] = File.expand_path(report[key]) }
Dir.chdir(File.dirname(ARGV.first)) do
  puts JSON.generate(Hgb::BugReplay.new(report).run)
end
