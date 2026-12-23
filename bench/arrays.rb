def update(values, passes)
  total = 0
  while passes > 0
    i = 0
    while i < values.length
      values[i] = values[i] + i
      total += values[i]
      i += 1
    end
    passes -= 1
  end
  total
end

values = []
i = 0
while i < 500000
  values << i * 3 + 1
  i += 1
end
puts update(values, 6)
puts values[0]
puts values[-1]
