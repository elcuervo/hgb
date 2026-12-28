#!/usr/bin/env bash
set -eu
hgb=${1:-./hgb}
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
src=$dir/arrays.rb
cat > "$src" <<'RUBY'
def sum_tree(n)
  if n < 4
    n
  else
    sum_tree(n - 2) + sum_tree(n - 4)
  end
end

def large(n)
  if n < 2
    2305843009213693951
  else
    large(n - 1) + large(n - 2)
  end
end

def append(a, n)
  a << n
  0
end

def update(a, b)
  i = 0
  total = 0
  while i < a.length
    a[i] += i
    total += a[i]
    b[i] = a[i] + 1
    total += a[i]
    i += 1
  end
  total
end

puts sum_tree(-3)
puts sum_tree(0)
puts sum_tree(4)
puts sum_tree(27)
puts large(3)
a = [1]
b = a
a[0] = 7
b[0] = 8
puts a[0]
i = 0
a[i] = 7
b[i] = 8
puts a[i]
a[i] = 9
append(b, 17)
puts a[i]
a[append(b, 12)] = append(a, 13)
b[b.length] = -1
puts a[-1]
puts a
x = -9223372036854775808
y = -1
puts x % y
x = 9223372036854775807
puts x % y
puts x % 31
n = 9
j = 0
while j < 3
  puts n % 4
  n -= 7
  j += 1
end
puts -5 % n
RUBY
for n in 0 1 31 32 33 500000; do
  cat >> "$src" <<RUBY
values = []
i = 0
while i < $n
  values << i % 11
  i += 1
end
puts update(values, values)
puts values.length
RUBY
done
cat >> "$src" <<'RUBY'
def difference(left:, right:)
  left - right
end
def run(start)
  n = 2
  total = start
  while n < 7
    total += difference(right: 2, left: 5)
    total += 4
    n += 1
  end
  puts n
  total
end
puts run(-35)
puts run(9223372036854775772)
n = 7
while n < 3
  n += 1
end
puts n
def accumulate(values, index, count)
  i = 0
  while i < count
    values[index] += (i % 5) - 1
    i += 1
  end
  i
end
values = Array.new(4, 3)
other = values
puts accumulate(values, -1, 14)
puts accumulate(values, 999, 0)
puts other[-1]
counts = Array.new(3, 2)
counts[-1] += counts[0]
counts[1] *= counts[-1]
puts counts[-1]
puts counts[1]
idx = 1
3.times do |round|
  local = Array.new(4, round)
  5.times { |i| local[idx] = local[idx] ^ i }
  local[12] = 42
  puts local[-1]
  puts local.length
  puts local[idx]
  puts local[9].nil?
end
# The index changes on every iteration and the RHS observes the array.
i = 0
while i < 4
  other[i] += values[0]
  i += 1
end
puts other
RUBY
for passes in none reserve bounds forward remainder recursion local reduction all; do
  "$hgb" --diff "$src" --passes "$passes"
done
"$hgb" --diff "$src" --limit 2
# Negative underflow writes, nil arithmetic and i64 overflow trap.
# Compare both exit status and output up to the first failure.
ulimit -c 0
for expr in 'puts a[3] + 1' 'a[-2] = 4' 'puts x * 2' 'puts x % z'; do
  printf 'a = [1]\nx = 9223372036854775807\nz = 0\nputs 17\n%s\nputs 42\n' "$expr" > "$dir/trap.rb"
  for passes in none all; do
    "$hgb" "$dir/trap.rb" --passes "$passes" -o "$dir/$passes"
    status=0
    "$dir/$passes" > "$dir/$passes.out" 2> "$dir/$passes.err" || status=$?
    test "$status" != 0
    test "$(cat "$dir/$passes.out")" = 17
    printf '%s\n' "$status" > "$dir/$passes.exit"
    sed -n 's/^blood trap: \([^ ]*\).*/\1/p' "$dir/$passes.err" >> "$dir/$passes.exit"
  done
  cmp "$dir/none.exit" "$dir/all.exit"
done
cat > "$dir/seeds.rb" <<'RUBY'
x = ARGV[0].to_i
d = ARGV[1].to_i
puts x % d
RUBY
"$hgb" --diff "$dir/seeds.rb" -- -9223372036854775808 -1
"$hgb" --diff "$dir/seeds.rb" -- 9223372036854775807 -3
"$hgb" --diff "$dir/seeds.rb" -- -42 11
cat > "$dir/float.rb" <<'RUBY'
def change()
  puts 17
  2
end
bins = Array.new(2, 3)
bins[-3] += change()
puts 42
RUBY
for passes in none local; do
  "$hgb" "$dir/float.rb" --passes "$passes" -o "$dir/$passes"
  if "$dir/$passes" > "$dir/output" 2>"$dir/error"; then exit 1; fi
  printf '17\n' | cmp - "$dir/output"
done
# Opposite signs cannot be collapsed even if the net change is zero.
for delta in 'total += 2' 'total += 2; total += -2'; do
  printf 'total = 9223372036854775806\ni = 0\nwhile i < 2\n  %s\n  i += 1\nend\nputs total\n' "$delta" > "$dir/overflow.rb"
  for passes in none reduction; do
    "$hgb" "$dir/overflow.rb" --passes "$passes" -o "$dir/$passes"
    if "$dir/$passes" > "$dir/output" 2>"$dir/error"; then exit 1; fi
    grep -q integer_overflow "$dir/error"
    test ! -s "$dir/output"
  done
done
# CRuby promotes past i64 while both hgb configurations trap.
printf 'puts ARGV[0]\nx = 9223372036854775807\nputs x + 1\n' > "$dir/mismatch.rb"
if "$hgb" --diff "$dir/mismatch.rb" --bisect "$dir/repro" -- 'two words' 2> "$dir/diagnostic"; then exit 1; fi
cmp "$dir/repro/input.rb" "$dir/mismatch.rb"
grep -q 'two words' "$dir/repro/command.json"
grep -q 'no optimization isolated' "$dir/diagnostic"
