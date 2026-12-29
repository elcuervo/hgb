# frozen_string_literal: true

# Loaded with -r only for a trusted project --diff. Match the linker's one
# yield, not a timing or results-reporting harness.
raise 'expected HGB_HARNESS=once' unless ENV['HGB_HARNESS'] == 'once'

def run_benchmark(_hint)
  yield
end
