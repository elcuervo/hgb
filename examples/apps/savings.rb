# Monthly deposits in cents, nominal annual rate in basis points.
# Interest is rounded half up before the next deposit.
def balance(deposit, rate, months)
  amount = 0
  months.times do
    interest = (amount * rate + 60_000) / 120_000
    amount += interest + deposit
  end
  amount
end

deposit = Integer(ARGV[0] || 25000)
rate = Integer(ARGV[1] || 425)
years = Integer(ARGV[2] || 30)
raise 'deposit must be 0..1000000 cents' if deposit < 0 || deposit > 1000000
raise 'rate must be 0..1000 basis points' if rate < 0 || rate > 1000
raise 'years must be 1..50' if years < 1 || years > 50

months = years * 12
paid = deposit * months
final = balance(deposit, rate, months)
puts "contributions_cents=#{paid}"
puts "interest_cents=#{final - paid}"
puts "balance_cents=#{final}"
