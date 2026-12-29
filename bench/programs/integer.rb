# Mixing in the index prevents a fixed-multiplier modular jump ahead.
count = ARGV[0].to_i
value = ARGV[1].to_i
i = 0
while i < count
  value = ((value * 48271) ^ i) % 2147483647
  i += 1
end
puts value
