if ARGV.empty?
  require_relative 'deposit'
else
  require 'fiddle'
  library = Fiddle.dlopen(ARGV.fetch(0))
  i64 = Fiddle::TYPE_INT64_T
  calculate = Fiddle::Function.new(library['hgb_maturity'], [i64, i64], i64, need_gvl: true)
  trap = Fiddle::Function.new(library['blood_last_trap_code'], [], Fiddle::TYPE_INT32_T, need_gvl: true)
  Object.define_method(:maturity) do |cents, months|
    result = calculate.call(cents, months)
    code = trap.call
    raise RangeError, "Blood trap #{code}" unless code.zero?
    result
  end
end

def quote(amount, term)
  cents = Integer(amount, 10, exception: false)
  months = Integer(term, 10, exception: false)
  return unless cents&.between?(0, 100_000_000) && months&.between?(1, 360)

  maturity(cents, months).to_s
end
