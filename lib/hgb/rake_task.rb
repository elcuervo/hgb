# frozen_string_literal: true

require 'rake/tasklib'
require_relative '../hgb'

module Hgb
  class RakeTask < Rake::TaskLib
    def initialize(name = :hgb, config: nil, binary: nil)
      desc 'Check Ruby sources with hgb without booting the application'
      task name do
        result = Hgb.project(config: config, binary: binary)
        $stdout.write(result.stdout)
        $stderr.write(result.stderr)
        exit result.exitstatus unless result.success?
      rescue ConfigError, SystemCallError => e
        warn "hgb: #{e.message}"
        exit 2
      end
    end
  end
end
