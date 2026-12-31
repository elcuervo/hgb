# frozen_string_literal: true

# Run trusted ruby/spec files with MSpec on CRuby first. Compile only whole,
# self-contained example bodies, never individual successful assertions.
require 'json'
require 'open3'
require 'prism'
require 'tmpdir'

class RubySpecExamples
  DEFAULT = {
    integer: %w[abs allbits anybits bit_length ceil ceildiv digits div divmod even floor gcd gcdlcm integer lcm
                magnitude next nobits odd ord pred remainder size succ to_int truncate zero],
    numeric: %w[negative positive],
    array: %w[at compact drop empty first include index last max min minmax reverse rotate sort take uniq],
    string: %w[ascii_only bytesize chomp chop chr codepoints delete_prefix delete_suffix empty end_with
               include length lstrip ord reverse rstrip size start_with strip],
    nil: %w[nil to_f to_i to_s]
  }.flat_map { |group, names| names.map { |name| "core/#{group}/#{name}_spec.rb" } }.freeze

  FIXTURES = {}

  module FixtureHook
    def it_behaves_like(desc, meth, obj = nil)
      context = MSpec.current
      if context && meth.is_a?(Symbol)
        (RubySpecExamples::FIXTURES[context.object_id] ||= []) << meth
      end
      super
    end
  end

  attr_reader :rows

  def initialize(root)
    @root = File.expand_path(root)
    @rows = []
    @blocks = {}
  end

  def collect(files)
    ENV['MSPEC_RUNNER'] = '1'
    require 'mspec'
    require 'mspec/utils/script'
    @shared_helper = method(:it_behaves_like).source_location.first
    Object.prepend(FixtureHook) unless Object.ancestors.include?(FixtureHook)
    %i[before expectation passed exception].each { |event| MSpec.register(event, self) }
    MSpec.register_files(files.map { |file| File.realpath(file, @root) })
    MSpec.process
    abort 'CRuby reference suite failed' unless MSpec.exit_code.zero?
    abort 'no examples ran' if rows.empty?
  end

  def before(state)
    @current = { file: MSpec.file.delete_prefix("#{@root}/"), example: state.description,
                 expectations: 0, status: 'skipped' }
    rows << @current
  end

  def expectation(_state)
    @current[:expectations] += 1
  end

  def exception(failure)
    warn "#{failure.description}: #{failure.message}"
  end

  def passed(state, block)
    path, line = block.source_location
    @current[:location] = "#{path.delete_prefix("#{@root}/")}:#{line}"
    @current[:status] = 'unsupported'
    # Only MSpec's own it_behaves_like fixture is reproducible here.
    # Refuse arbitrary setup or teardown, including inherited hooks.
    hooks = %i[all each].flat_map { |scope| state.context.pre(scope) + state.context.post(scope) }
    if hooks.any? { |hook| hook.source_location.first != @shared_helper }
      @current[:reason] = 'context hooks'
      return
    end
    bodies = @blocks[path] ||= index_examples(path)
    body = bodies[line]
    unless body&.one? && body.first.is_a?(Prism::StatementsNode)
      @current[:reason] = 'indirect or ambiguous example'
      return
    end
    fixture = unless hooks.empty?
      methods = FIXTURES[state.context.object_id]
      chosen = methods && methods.uniq.one? ? methods.first : nil
      chosen || block.binding.receiver.instance_variable_get(:@method) ||
        state.context.instance_variable_get(:@method)
    end
    source = translate(body.first.body, @current[:expectations], fixture)
    if source
      @current[:source] = source
    else
      @current[:reason] = 'requires a matcher, fixture or nested example outside the adapter'
    end
  end

  private

  def index_examples(path)
    index = {}
    pending = [Prism.parse_file(path).value]
    until pending.empty?
      node = pending.pop
      if node.is_a?(Prism::CallNode) && node.name == :it && node.block.is_a?(Prism::BlockNode)
        (index[node.block.location.start_line] ||= []) << node.block.body
      else
        pending.concat(node.compact_child_nodes)
      end
    end
    index
  end

  # MSpec has already checked the matcher. Expose the value under test
  # (or the predicate result) to --diff, preserving receiver evaluation,
  # assignments and ordering. Never count a partial example as a match.
  def translate(statements, expectations, fixture)
    count = 0
    lines = statements.map do |stmt|
      if stmt.is_a?(Prism::LocalVariableWriteNode)
        next stmt.slice
      end
      return unless stmt.is_a?(Prism::CallNode) && !stmt.block
      matcher = stmt.receiver
      return unless matcher.is_a?(Prism::CallNode) && %i[should should_not].include?(matcher.name)
      return unless matcher.receiver && !matcher.arguments && !matcher.block
      receiver = matcher.receiver.slice
      args = stmt.arguments&.arguments || []
      count += 1
      case stmt.name
      when :==, :eql?
        return unless args.one?
        "p (#{receiver})\np (#{args.first.slice})"
      when :is_a?, :instance_of?, :equal?, :zero?, :empty?, :nil?, :even?, :odd?, :positive?, :negative?, :integer?,
           :ascii_only?, :start_with?, :end_with?
        "p (#{receiver}).#{stmt.name}(#{args.map(&:slice).join(', ')})"
      else
        return
      end
    end
    return unless count.positive? && count == expectations
    return if lines.any? { |line| line.match?(/\b(?:mock\w*|should\w*|it_behaves_like)\b/) }

    expand_helpers(lines.join("\n"), fixture)
  end

  # Supply the same integer fixtures as mspec/helpers/numeric. Keep the
  # arithmetic and every call under test in Ruby source, not in the driver.
  def expand_helpers(source, fixture)
    pending = [Prism.parse(source).value]
    edits = []
    until pending.empty?
      node = pending.pop
      if node.is_a?(Prism::CallNode) && node.name == :send && !node.block && fixture.is_a?(Symbol)
        selector, *rest = node.arguments&.arguments
        if selector.is_a?(Prism::InstanceVariableReadNode) && selector.name == :@method
          if node.receiver && rest.empty? && fixture.to_s.match?(/\A[a-z_]\w*[!?]?\z/)
            edits << [node.message_loc.start_offset...node.location.end_offset, fixture.to_s]
            pending << node.receiver
            next
          elsif !node.receiver && fixture == :Integer && rest.one? && rest.first.is_a?(Prism::IntegerNode)
            # Integer(literal) supplies the receiver, not the method under test.
            edits << [node.location, "(#{rest.first.slice})"]
            next
          end
        end
      end
      if node.is_a?(Prism::CallNode) && !node.receiver && !node.block
        args = node.arguments&.arguments || []
        if %i[fixnum_max fixnum_min].include?(node.name) && args.empty?
          edits << [node.location, "(#{send(node.name)})"]
          next
        elsif node.name == :bignum_value && args.size <= 1 && (args.empty? || args.first.is_a?(Prism::IntegerNode))
          raise 'unexpected MSpec integer fixture' unless bignum_value == 2**64
          edits << [node.location, "((2 ** 64) + (#{args.first&.slice || 0}))"]
          next
        end
      end
      pending.concat(node.compact_child_nodes)
    end
    edits.map! { |loc, value| [loc.is_a?(Range) ? loc : loc.start_offset...loc.end_offset, value] }
    edits.sort_by { |range, _| -range.begin }.each do |range, value|
      source.bytesplice(range, value)
    end
    source
  end
end

class NativeExamples
  def initialize(hgb, dir)
    @hgb = File.expand_path(hgb)
    @file = File.join(dir, 'examples.rb')
  end

  def run(rows)
    accepted = rows.select do |row|
      next unless row[:source]

      File.write(@file, program([row]))
      output, status = Open3.capture2e(@hgb, '--check', @file)
      next true if status.success?

      row[:status] = status.exitstatus == 1 ? 'rejected' : 'failed'
      row[:reason] = output.delete_prefix(@file).strip
      false
    end
    accepted.each_slice(32) { |batch| compare(batch) }
  end

  private

  def program(batch)
    batch.each_with_index.map do |row, i|
      "def example_#{i}\n#{row.fetch(:source)}\nnil\nend\nexample_#{i}()\n"
    end.join
  end

  def compare(batch)
    File.write(@file, program(batch))
    output, status = Open3.capture2e(@hgb, '--diff', @file, binmode: true)
    if status.success? && output.include?('native output matches CRuby')
      batch.each { |row| row[:status] = 'match' }
    elsif batch.one?
      batch.first.update(status: 'failed', reason: output.delete_prefix(@file).byteslice(0, 1024).scrub)
    else
      batch.each_slice((batch.length + 1) / 2) { |half| compare(half) }
    end
  end
end

return unless $PROGRAM_NAME == __FILE__

hgb, root, report, *files = ARGV
abort 'usage: ruby -I /path/to/mspec/lib bench/harnesses/rubyspec.rb HGB RUBY_SPEC_ROOT NEW_REPORT.json [SPEC_FILE ...]' unless report
abort 'run with CRuby 4' unless RUBY_ENGINE == 'ruby' && RUBY_VERSION.start_with?('4.')
abort "report already exists: #{report}" if File.exist?(report)
examples = RubySpecExamples.new(root)
examples.collect(files.empty? ? RubySpecExamples::DEFAULT : files)
Dir.mktmpdir('hgb-rubyspec') { |dir| NativeExamples.new(hgb, dir).run(examples.rows) }
counts = examples.rows.map { |row| row[:status] }.tally
puts "#{examples.rows.size} examples: #{counts}"
File.write(report, JSON.pretty_generate(ruby: RUBY_DESCRIPTION, counts:, results: examples.rows), mode: 'wx')
exit(counts.fetch('failed', 0).zero? && counts.fetch('match', 0).positive?)
