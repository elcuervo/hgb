# frozen_string_literal: true

require 'json'
require 'open3'
require 'rbconfig'
require_relative 'hgb/config'

module Hgb
  VERSION = File.read(File.expand_path('../VERSION', __dir__)).chomp.freeze

  Result = Struct.new(:stdout, :stderr, :status) do
    def success?
      status.success?
    end

    def exitstatus
      status.exitstatus || 128 + status.termsig
    end

    # A failing check can still have a full JSON or SARIF report. Don't
    # attempt to parse text or replace diagnostics on a failed launch.
    def report
      @report ||= JSON.parse(stdout)
    end
  end

  class << self
    def audit(path = '.', format: :json, binary: nil)
      run(binary, '.', path: path, format: format)
    end

    def flow(path = '.', format: :json, binary: nil)
      run(binary, '.', mode: 'flow', path: path, format: format)
    end

    def workers(path = '.', format: :json, binary: nil, worker_bases: [], queues: nil, iteration_module: nil)
      options = { worker_bases: worker_bases, queues: queues, iteration_module: iteration_module }.compact
      run(binary, '.', mode: 'workers', path: path, format: format, **options)
    end

    def project(config: nil, binary: nil)
      return audit(binary: binary) if config.nil? && !File.exist?('.hgb.yml')

      file = File.expand_path(config || '.hgb.yml')
      run(binary, File.dirname(file), **Config.read(file))
    rescue ConfigError => e
      raise ConfigError, "#{file}: #{e.message}"
    end

    private

    def run(binary, directory, **options)
      arguments = Config.arguments(**options)
      # Use this gem's launcher and interpreter, not a different installation
      # (or a project binstub) found via PATH. Resolve overrides before chdir.
      command = if binary
                  [File.expand_path(binary)]
                else
                  [RbConfig.ruby, '--disable-gems', File.expand_path('../exe/hgb', __dir__)]
                end
      env = { 'RUBYOPT' => nil, 'RUBYLIB' => nil, 'HGB_RAILS_RUBY' => ENV.fetch('HGB_RAILS_RUBY', RbConfig.ruby) }
      if ENV.key?('HGB_RAILS_FRONTEND')
        env['HGB_RAILS_FRONTEND'] = File.expand_path(ENV.fetch('HGB_RAILS_FRONTEND'))
      end
      Result.new(*Open3.capture3(env, *command, *arguments, chdir: directory))
    end
  end
end
