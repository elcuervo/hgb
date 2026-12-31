# Monthly interest on cents at 6% nominal APR, rounded half up.
#: (Integer, Integer) -> Integer
def maturity(cents, months)
  months.times do
    cents += (cents + 100) / 200
  end
  cents
end
