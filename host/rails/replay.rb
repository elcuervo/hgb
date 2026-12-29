# frozen_string_literal: true

module Hgb
  class ReplayMismatch < StandardError; end

  # The test owns the record, transaction and allowlist. A report cannot
  # select arbitrary Ruby methods or cause a Rails application to boot.
  def self.replay!(result, actions, &read_state)
    raise ArgumentError, 'expected a counterexample' unless result.fetch('verdict') == 'VIOLATED'
    trace = result.fetch('trace')
    calls = trace.map { |step| actions.fetch(step.fetch('action')) }
    current = read_state.call.to_s
    raise ReplayMismatch, "unexpected initial state: #{current}" unless current == result.fetch('initial')

    trace.each_with_index do |step, i|
      raise ReplayMismatch, "unexpected state before step #{i + 1}" unless current == step.fetch('before')
      calls[i].call
      current = read_state.call.to_s
      unless current == step.fetch('after')
        raise ReplayMismatch, "#{step.fetch('action')}: expected #{step.fetch('after')}, observed #{current}"
      end
    end
    target = result.fetch('target')
    case result.fetch('property')
    when 'terminal' then return true if trace.last&.fetch('before') == target && current != target
    when 'forbid' then return true if current == target
    end
    raise ReplayMismatch, 'trace does not violate the rule'
  end
end
