#: (Array[Integer], Integer) -> Array[Integer]
def append(values, n)
  values << n
  values
end

#: (bool, String, String) -> String
def choose(condition, yes, no)
  if condition
    yes
  else
    no
  end
end

numbers = [1, 2] #: Array[Integer]
result = append(numbers, 3)
complete = result.length == 3 #: bool
puts choose(complete, 'ready', 'waiting')
puts choose(false, 'yes', 'no')
puts numbers
