# Fold the input stream into two dependent fields on one receiver.
class Accumulator
  def initialize(seed)
    @left = seed
    @right = 0
  end

  def update(value)
    @left = ((@left ^ value) + @right) & 2147483647
    @right = (@right + @left) & 2147483647
  end

  def digest
    @left ^ @right
  end
end

count = ARGV[0].to_i
accumulator = Accumulator.new(ARGV[1].to_i)
i = 0
while i < count
  accumulator.update(i)
  i += 1
end
puts accumulator.digest
