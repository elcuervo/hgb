# Roll consecutive integer IDs into a checksum. Both inputs arrive at runtime.
count = ARGV[0].to_i
value = ARGV[1].to_i
i = 1
while i <= count
  value = (value * 31 + i) % 65521
  i += 1
end
puts value
