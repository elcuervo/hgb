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
for passes in none reserve bounds forward remainder recursion all; do
  "$hgb" --diff "$src" --passes "$passes"
done
"$hgb" --diff "$src" --limit 2
# Sparse reads/writes and i64 overflow are outside the CRuby contract.
# Compare both exit status and output up to the first failure.
ulimit -c 0
for expr in 'puts a[3]' 'a[3] = 4' 'puts a[-2]' 'puts x * 2' 'puts x % z'; do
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
# A Ruby-compatible nil read vs a deliberate hgb trap is not an optimization bug.
printf 'puts ARGV[0]\na = []\nputs a[0]\n' > "$dir/mismatch.rb"
if "$hgb" --diff "$dir/mismatch.rb" --bisect "$dir/repro" -- 'two words' 2> "$dir/diagnostic"; then exit 1; fi
cmp "$dir/repro/input.rb" "$dir/mismatch.rb"
grep -q 'two words' "$dir/repro/command.json"
grep -q 'no optimization isolated' "$dir/diagnostic"
