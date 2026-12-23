def double(values)
  i = 0
  while i < values.length
    values[i] = values[i] * 2
    i += 1
  end
  values
end

numbers = [1, 2, 3]
numbers << 4
alias_of_numbers = double(numbers)
alias_of_numbers.push(10)
puts numbers[-1]

total = 0
i = 0
until i == numbers.size
  total += numbers[i]
  i += 1
end
puts total
