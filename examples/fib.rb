def fib(n)
  if n < 2
    n
  else
    fib(n - 1) + fib(n - 2)
  end
end

puts fib(0)
puts fib(1)
puts fib(10)
puts fib(20)
