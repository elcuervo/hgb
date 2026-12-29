def fib(n)
  return n if n < 2

  fib(n - 1) + fib(n - 2)
end

p fib(0), fib(1), fib(10), fib(20)
