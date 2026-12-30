# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-summaries') do |root|
  callers = <<~'RUBY'
    module Shop
      class Enrollment
        def enroll
          candidate = self.prefetch
          candidate || register
        end

        def reduced
          exact || register
        end

        def propagated
          from_helper || register
        end

        def known_argument
          resolve(:valid).id
        end

        def optional(flag)
          customer = resolve(flag)
          customer.id
        end

        def unreachable
          check!
          register
        end

        def guarded(flag)
          customer = resolve(flag)
          return if customer.nil?
          customer.id
        end

        def compound(flag, enabled)
          customer = resolve(flag)
          return if customer.nil? || !enabled || customer.to_sym == :unknown
          customer.upcase
        end

        def guarded_blank(flag, enabled)
          customer = resolve(flag)
          customer.blank? || !enabled || customer.upcase
        end

        def safe_guard(flag)
          customer = resolve(flag)
          customer&.equal?(customer.to_sym) && customer.upcase
        end

        def safe_predicate(flag)
          customer = resolve(flag)
          return if customer&.to_sym.nil?
          customer.upcase
        end

        def negated(flag, enabled)
          customer = resolve(flag)
          return if !(enabled && !customer.nil?)
          customer.upcase
        end

        def aliased(flag)
          customer = resolve(flag)
          saved = customer
          missing = saved.nil?
          return if missing
          customer.upcase
        end

        def fallback(flag)
          customer = resolve(flag)
          customer ||= :guest
          customer.upcase
        end

        def checked(flag)
          customer = resolve(flag)
          alias_of_customer = customer
          customer.to_sym
          alias_of_customer.upcase
          customer
        end

        def nested_argument(flag)
          customer = resolve(flag)
          customer.start_with?(customer.to_sym.to_s)
        end

        def after_check(flag)
          checked(flag).upcase
        end

        def after_skip(flag)
          customer = resolve(flag)
          customer&.to_sym
          customer.hash
          customer.instance_of?(Symbol)
          customer.upcase
        end

        def changed_in_guard(flag)
          customer = resolve(true)
          return if customer.nil? || (customer = resolve(flag)).equal?(:created)
          customer.upcase
        end

        def changed_in_argument(flag)
          rows = maybe_rows(flag)
          rows.push(rows = resolve(!flag))
          rows.upcase
        end

        def reread(rows)
          return if first_row(rows).nil?
          rows.clear
          first_row(rows).upcase
        end

        def filtered_override
          candidate = from_helper
          return if candidate.nil? || candidate
          candidate || register
        end

        def filtered_nil
          candidate = exact
          return if candidate.nil? || candidate
          candidate || register
        end

        def converted(flag)
          resolve(flag)&.id
          resolve(flag).to_s
          (resolve(flag) || Directory.create).id
        end

        def reassigned(flag)
          customer = resolve(flag)
          customer = Directory.create
          customer.id
        end

        def no_write
          exact || default_value
        end

        def no_exception
          ordinary || register
        end

        def handled_error
          handled || register
        end

        def keep_exception
          unmasked || register
        end

        def truthy_override
          existing || register
        end

        def unknown(other)
          other.exact || register
          other.resolve.id
          opaque.id
        end

        def recursive
          cycle.id
        end

        def self.class_call
          self.resolve.id
        end
      end
    end
  RUBY
  helpers = <<~'RUBY'
    module Shop
      class Enrollment
        class Ambiguous < StandardError; end

        def prefetch
          return lookup
        end

        def lookup
          rows = Directory.search.to_a
          raise Ambiguous if rows.size > 1
        rescue Ambiguous
          nil
        ensure
          return rows&.first
        end

        def exact
          raise IOError
        ensure
          return nil
        end

        def from_helper
          check!
        ensure
          return false
        end

        def check!
          reject!
        end

        def reject!
          raise IOError
        end

        def register
          persist
        end

        def persist
          Directory.create
        end

        def default_value
          return :existing
          Directory.create
        end

        def resolve(flag)
          return unless flag
          Directory.create
        end

        def maybe_rows(flag)
          [] if flag
        end

        def first_row(rows)
          rows.first
        end

        def self.resolve
          :present
        end

        def ordinary
          true
        ensure
          return nil
        end

        def handled
          raise IOError
        rescue IOError
          nil
        ensure
          return nil
        end

        def unmasked
          raise IOError
        ensure
          nil
        end

        def existing
          raise IOError
        ensure
          return :present
        end

        def cycle
          cycle_again
        end

        def cycle_again
          cycle
        end
      end

      class Directory
        def self.search = raise(IOError)
        def self.create = :created
      end
    end
  RUBY
  File.write(File.join(root, 'callers.rb'), callers)
  File.write(File.join(root, 'helpers.rb'), helpers)
  File.write(File.join(root, 'ambiguous.rb'), <<~'RUBY')
    class Reopened
      def result = nil
      def consumer = result.id
    end
    class Reopened
      def result = :ok
    end
  RUBY
  File.write(File.join(root, 'cached.rb'), <<~'RUBY')
    class Serializer
      def data
        @data ||= load_data(fetch)
      end
      def load_data(values)
        return unless values
        values.dup
      end
      def first
        data.keys
      end
      def second
        data.values
      end
    end
  RUBY
  raw, err, status = Open3.capture3(ARGV.fetch(0), 'verify', root, '--bugs', '--json', '--replay')
  raise "#{raw}\n#{err}" unless status.success?
  cache = JSON.parse(raw).fetch('findings').select { |f| f['kind'] == 'nil-cache' }
  raise cache.inspect unless cache.one? && cache.first['method'] == 'data'
  trace = cache.first.fetch('trace').join(' ')
  raise trace unless trace.match?(/load_data.*values can be nil or false.*first.*keys.*second.*values/)
  kinds = %w[masked-fallback nil-return after-raise]
  findings = JSON.parse(raw).fetch('findings').select { |f| kinds.include?(f['kind']) }
  nil_sends = {
    'optional' => %w[id], 'checked' => %w[to_sym], 'after_skip' => %w[upcase],
    'changed_in_guard' => %w[upcase], 'changed_in_argument' => %w[push upcase], 'reread' => %w[upcase],
    'nested_argument' => %w[to_sym]
  }
  masked = %w[enroll reduced propagated filtered_override]
  expected = masked.map { |name| [name, 'masked-fallback'] } + [['unreachable', 'after-raise']]
  actual = findings.reject { |f| f['kind'] == 'nil-return' }.map { |f| f.values_at('method', 'kind') }
  raise findings.inspect unless actual.sort == expected.sort
  sends = findings.select { |f| f['kind'] == 'nil-return' }.group_by { |f| f['method'] }
  actual_sends = sends.transform_values do |group|
    group.sort_by { |f| f['line'] }.map { |f| f['trace'].last[/dispatches \.(\w+)/, 1] }
  end
  raise findings.inspect unless actual_sends == nil_sends
  findings.each do |f|
    verdict = f['method'] == 'optional' ? 'COUNTEREXAMPLE' : 'REVIEW'
    raise f.inspect unless f['scope'] == 'Shop::Enrollment' && f['file'] == 'callers.rb' && f['verdict'] == verdict
    raise f.inspect unless f['trace'].all? { |step| step.match?(/\.rb:L[1-9]\d* /) }
    if f['method'] == 'optional'
      raise f.inspect unless f['replay'].empty? && f['evidence'].include?('flag = nil')
    elsif f['method'] == 'reduced'
      raise f.inspect unless f['replay'] == 'ensure' && f['inputs'].empty? && !f['evidence'].empty?
    else
      raise f.inspect unless f['replay'].empty? && f['evidence'].empty?
    end
    trace = f['trace'].join(' ')
    case f['method']
    when 'enroll'
      raise f.inspect unless callers.lines.fetch(f['line'] - 1).include?('candidate || register')
      raise f.inspect unless trace.match?(/prefetch.*lookup.*Directory\.search.*ensure.*nil.*\|\|.*register.*persist.*Directory\.create/)
    when 'propagated'
      raise f.inspect unless trace.match?(/check!.*reject!.*IOError.*ensure.*false.*Directory\.create/)
    when 'optional'
      raise f.inspect unless trace.match?(/resolve.*nil.*\.id/)
    when 'unreachable'
      raise f.inspect unless trace.match?(/check!.*reject!.*IOError/)
    end
  end

  # Differential check against only these trusted, dependency-free fixtures.
  sandbox = Module.new
  sandbox.module_eval(callers, 'callers.rb')
  sandbox.module_eval(helpers, 'helpers.rb')
  service = sandbox.const_get(:Shop)::Enrollment.new
  masked.each { |name| raise name unless service.public_send(name) == :created }
  raise unless service.guarded(false).nil? && service.truthy_override == :present && service.filtered_nil.nil?
  raise unless service.compound(false, true).nil? && service.compound(true, true) == :CREATED
  raise unless service.negated(false, true).nil? && service.negated(true, true) == :CREATED
  raise unless service.safe_guard(false).nil? && service.safe_guard(true) == :CREATED
  raise unless service.safe_predicate(false).nil? && service.safe_predicate(true) == :CREATED
  raise unless service.aliased(false).nil? && service.fallback(false) == :GUEST && service.after_check(true) == :CREATED
  nil_sends.each do |name, messages|
    messages.each_with_index do |message, index|
      argument = case name
                 when 'reread' then [:created]
                 when 'optional' then nil
                 else index.positive?
                 end
      service.public_send(name, argument)
      raise "expected nil dispatch in #{name}"
    rescue NoMethodError => e
      raise unless e.receiver.nil? && e.name.to_s == message
    end
  end
  %i[unreachable keep_exception].each do |name|
    begin
      service.public_send(name)
      raise 'expected pending exception'
    rescue IOError
      # The write is skipped.
    end
  end

  source = <<~'RUBY'
    class Catalog
      def initialize(rows)
        @rows = rows
      end

      def selected
        @rows.items.find { |item| item.primary? } || @rows.items.detect { |item| item.secondary? }
      end
      def show
        selected.title
      end
      def current
        @current ||= @rows.items.first
      end
      def cached
        current.title
      end
      def choice
        @choice ||= @rows.items.first
      end
      def guarded
        return unless choice
        choice.title
      end
      def labels(kind)
        case kind
        when :daily then [1]
        when :weekly then [2]
        end
      end
      def list(kind)
        labels(kind).reverse.detect { |x| x.positive? }
      end
      def primary(records)
        records.items.first
      end
      def ready?(item)
        %w[ready waiting].include?(item.status) && item.active?
      end
      def deliver(records)
        row = primary(records)
        unless ready?(row)
          return row.reason
        end
        row.title
      rescue ArgumentError
        false
      end
      def <=>(other)
        return if !other.is_a?(Class)
        1
      end
      def smaller(other)
        (self <=> other) <= 0
      end
      def groups(id, kind = :other)
        case kind
        when :new, :old then [id]
        end
      end
      def ungrouped
        groups(1).reverse
      end
      def filter(enabled: nil)
        return nil if enabled.nil?
        [1]
      end
      def filtered
        filter.reverse
      end
      def lookup
        records = Directory.search.to_a
      ensure
        return records&.first
      end
      def register
        lookup || Directory.create
      end
      def download(path)
        File.open(path).read
      end
    end
    class Directory
      def self.search = raise(IOError)
      def self.create = :created
    end
  RUBY
  fixture = File.join(root, 'witnesses.rb')
  File.write(fixture, source)
  env = { 'PATH' => '', 'HGB_RAILS_RUBY' => '/no/ruby', 'HGB_RAILS_FRONTEND' => '/no/prism' }
  raw, err, status = Open3.capture3(env, ARGV.fetch(0), 'verify', fixture, '--bugs', '--runtime', 'blood', '--json')
  raise "#{raw}\n#{err}" unless status.success?
  findings = JSON.parse(raw).fetch('findings')
  cases = findings.to_h { |f| [f.fetch('method'), f] }
  sandbox = Module.new
  sandbox.module_eval(source, fixture)
  catalog = sandbox.const_get(:Catalog)
  proof = cases.fetch('choice')
  raise proof.inspect unless proof['verdict'] == 'PROVED' && proof['trace'].last.include?('nil excluded')
  values = Struct.new(:items).new([])
  example = catalog.new(values)
  raise proof.inspect unless example.guarded.nil?
  values.items << Struct.new(:title).new('cached')
  raise proof.inspect unless example.guarded == 'cached'
  values.items.clear
  raise proof.inspect unless example.guarded == 'cached'
  earlier = findings.select { |f| f['method'] == 'deliver' }
  raise earlier.inspect unless earlier.size == 2 && earlier.all? { |f| f['verdict'] == 'PROVED' && f['trace'].join.include?('nil.status') }
  begin
    example.deliver(values)
    raise earlier.inspect
  rescue NoMethodError => e
    raise unless e.receiver.nil? && e.name == :status
  end
  { 'smaller' => :<=, 'ungrouped' => :reverse, 'filtered' => :reverse }.each do |name, message|
    f = cases.fetch(name)
    raise f.inspect unless f['kind'] == 'nil-return' && f['verdict'] == 'COUNTEREXAMPLE'
    raise f.inspect unless f['inputs'] == (name == 'smaller' ? [0] : [])
    begin
      example.public_send(name, *f['inputs'])
      raise f.inspect
    rescue NoMethodError => e
      raise unless e.receiver.nil? && e.name == message
    end
  end
  raise unless example.smaller(Class) == false && example.groups(1, :new) == [1] && example.filter(enabled: true) == [1]
  %w[show current list register download].each do |name|
    f = cases.fetch(name)
    raise f.inspect unless f['verdict'] == 'COUNTEREXAMPLE' && !f['evidence'].empty?
    inputs = f.fetch('inputs')
    rows = Struct.new(:items).new([])
    subject = catalog.new(rows)
    case name
    when 'show', 'current', 'list'
      if name == 'list'
        raise f.inspect unless inputs.size == 1
      else
        raise f.inspect unless inputs == [rows.items.size] * (name == 'show' ? 2 : 1)
      end
      begin
        name == 'list' ? subject.list(*inputs) : subject.public_send(name == 'show' ? :show : :cached)
        raise f.inspect
      rescue NoMethodError => e
        raise unless e.receiver.nil? && e.name == (name == 'list' ? :reverse : :title)
      end
      if name == 'current'
        rows.items << Struct.new(:title).new('found')
        raise f.inspect unless subject.cached == 'found'
      end
    when 'register'
      raise f.inspect unless subject.register == :created && f['trace'].join.include?('IOError')
    when 'download'
      path = File.join(root, 'empty')
      File.write(path, '')
      File.open(path) do |io|
        raise f.inspect unless inputs == [io.size] && io.read == '' && !io.closed?
      end
    end
  end
end
