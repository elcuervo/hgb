orders = [1, 2, 3, 4]
orders << 5

price = 2
puts orders.last * price
puts orders.sum { |qty| qty * price }
