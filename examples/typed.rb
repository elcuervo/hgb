#: (Array[Integer], Integer) -> Array[Integer]
def append(numbers, value)
  numbers << value
end

#: (bool, String, String) -> String
def choose(condition, yes, no)
  condition ? yes : no
end

numbers = [1, 2] #: Array[Integer]
complete = append(numbers, 3).size == 3

puts choose(complete, "ready", "waiting")
puts choose(numbers.empty?, "yes", "no")
puts numbers
