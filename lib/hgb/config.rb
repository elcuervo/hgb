# frozen_string_literal: true

module Hgb
  class ConfigError < ArgumentError; end

  module Config
    WORKER_KEYS = %i[worker_bases iteration_module queues].freeze
    KEYS = (%i[mode path format] + WORKER_KEYS).freeze

    # Walk the small allowed YAML shape directly: no object construction,
    # implicit merges, alias expansion or silent overwrites of duplicate keys.
    def self.read(file)
      require 'psych'
      source = File.read(file)
      raise ConfigError, 'ERB is not supported' if source.include?('<%')
      documents = Psych.parse_stream(source, filename: file).children
      root = documents.first.root if documents.one?
      unless root&.mapping? && !root.tag && !root.anchor
        raise ConfigError, 'expected one YAML mapping'
      end

      scanner = Psych::ScalarScanner.new(Psych::ClassLoader::Restricted.new([], []))
      scalar = lambda do |node|
        unless node.scalar? && !node.tag && !node.anchor && (!node.plain || scanner.tokenize(node.value).is_a?(String))
          raise ConfigError, 'expected a literal string; quote ambiguous values'
        end
        node.value
      end
      options = {}
      root.children.each_slice(2) do |key, value|
        name = scalar.call(key)
        field = KEYS.find { |k| k.to_s == name }
        raise ConfigError, "unknown key: #{name}" unless field
        raise ConfigError, "duplicate key: #{name}" if options.key?(field)
        options[field] = if field == :worker_bases && value.sequence? && !value.tag && !value.anchor
                           value.children.map(&scalar)
                         else
                           scalar.call(value)
                         end
      end
      %i[path queues].each do |field|
        path = options[field]
        if path && (path.start_with?('/', '~') || path.split('/').include?('..'))
          raise ConfigError, "#{field} must be a project-relative path"
        end
      end
      options
    rescue Psych::Exception, SystemCallError => e
      raise ConfigError, e.message
    end

    def self.arguments(mode: 'audit', path: '.', format: :json, **options)
      raise ConfigError, 'expected mode: audit, flow or workers' unless %w[audit flow workers].include?(mode)
      unless mode == 'workers' || options.empty?
        raise ConfigError, "#{options.keys.join(', ')} requires mode: workers"
      end
      format = format.to_s
      unless %w[text json].include?(format) || (mode == 'audit' && format == 'sarif')
        raise ConfigError, "unsupported #{mode} format: #{format}"
      end

      path = path_argument(path)
      args = mode == 'audit' ? ['audit', path] : ['verify', path, "--#{mode}"]
      if mode == 'workers'
        bases = options.fetch(:worker_bases, [])
        raise ConfigError, 'worker_bases must be a list' unless bases.is_a?(Array)
        bases.each { |base| args.push('--worker-base', constant(base)) }
        args.push('--iteration-module', constant(options[:iteration_module])) if options.key?(:iteration_module)
        args.push('--queues', path_argument(options[:queues])) if options.key?(:queues)
      end
      args << "--#{format}" unless format == 'text'
      args
    end

    def self.path_argument(value)
      path = File.path(value)
      if path.strip.empty? || path.start_with?('-') || path.include?("\0")
        raise ConfigError, 'expected a path, not a blank value or flag'
      end
      path
    end

    def self.constant(name)
      unless name.is_a?(String) && name.match?(/\A[A-Z]\w*(?:::[A-Z]\w*)*\z/)
        raise ConfigError, "expected a Ruby constant name: #{name.inspect}"
      end
      name
    end
  end
end
