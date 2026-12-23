# Park-Miller recurrence: each iteration depends on the previous result.
def advance(n)
  value = 1
  while n > 0
    value = (value * 48271) % 2147483647
    n -= 1
  end
  value
end

puts advance(4000000)
