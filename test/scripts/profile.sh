#!/usr/bin/env bash
set -eu
hgb=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HGB_RUNTIME_SRC=${HGB_RUNTIME_SRC:-"$PWD/src"}
unset RUBYLIB
entry="$work/app.rb"
profile="$work/profile.json"
exe="$work/app"
cat > "$work/definitions.rb" <<'RUBY'
class Meter
  def sum(n, total)
    while n > 0
      total += n
      n -= 1
    end
    total # literal $name in a profile must not become Blood interpolation
  end
  alias_method :saved, :sum
  def add(x, y)
    x + y
  end
  def rem(x, y)
    x % y
  end
  def observe(x)
    puts 'argument'
    x
  end
  def cold(n)
    n * 10
  end
  def scaled(x, n, divisor)
    scale(x, n, divisor)
  end
end
def scale(x, n, divisor)
  n.times do
    x /= divisor
  end
  x
end
def rendered(left, right)
  x = Integer(left, 10, exception: false)
  y = Integer(right, 10, exception: false)
  return unless x&.between?(0, 1_000) && y&.between?(0, 10)
  ratio(x, y).to_s
end
def ratio(top, bottom)
  top / bottom
end
class Params
  def initialize(data)
    @data = data
  end
  def [](key)
    @data[key]
  end
end
class Pipeline
  def initialize(destination)
    @destination = destination
  end
  def relay!(event, &callback)
    event[:stage] = 'entered'
    @destination.deliver(event, &callback)
  end
end
class Sink
  def deliver(event, &callback)
    value = event[:message]
    value = callback.call(value) if callback
    if String === value
      [event[:stage], value]
    elsif value
      [value]
    else
      []
    end
  end
end
class ParentDefault
  def pick(seed, *rest)
    seed
  end
end
class ChildDefault < ParentDefault
  def pick(seed, value = super)
    [value]
  end
end
def inline_probe(&action)
  probe = lambda { block_given? }
  probe.call
end
def with_item(item, &work)
  work.call(item)
end
def decorate(prefix)
  lambda { |name| return prefix + name }
end
def accumulator(total)
  lambda { |step| total += step }
end
def transform(number)
  with_item(number) { |n| n * 2 }
end
UPPER = lambda { |s| s.upcase }
class Batch
  def classify(log, value)
    log << 'body'
    require_relative 'absent_in_profile' if value == 0
    raise 'bad' if value == 1
    return 'early' if value == 2
    value
  rescue LoadError
    log << 'missing'
    'load'
  rescue RuntimeError, StandardError => error
    log << 'raised'
    error.message
  else
    log << 'else'
    'ok'
  ensure
    log << 'cleanup'
  end
  def replace_failure
    require_relative 'absent_in_profile'
  ensure
    return 'override'
  end
  def matches(text)
    /ab/ === text
  end
  def forward(first, *tail, label:, &format)
    pack(first, *tail, label:, size: tail.length, &format)
  end
  def pack(first, *tail, size:, label: 'default', &format)
    first = format.call(first) if format
    [label, first, size, tail]
  end
  def pair(left = 'default', right)
    [left, right]
  end
  def checked(log, value)
    log << 'start'
    raise 'rejected' if value == 0
    return value
  ensure
    log << 'finish'
  end
  def attempt(log, value)
    checked(log, value)
  rescue StandardError => error
    error.message
  end
  def recover(value)
    begin
      raise 'bad' if value == 0
      value
    rescue
      'recovered'
    end
  end
end
def counter(seed)
  add = lambda do |step|
    seed += step
  end
  read = lambda do
    seed
  end
  [add, read]
end
REPORT = lambda do |query|
  next [404, ['missing']] unless query[:enabled] && query['data']
  text = rendered(query['data'][:count], query['divisor'])
  [text ? 200 : 422, [text || 'invalid']]
end
RUBY
cat > "$entry" <<'RUBY'
require_relative 'definitions'
m = Meter.new
puts m.sum(4, 1)
puts m.saved(2, 3)
puts m.add(1, 2)
puts m.add(3, 4)
puts m.rem(-5, 3)
puts m.rem(5, -3)
puts m.observe('one')
puts m.observe('two')
puts m.observe(1)
puts m.observe(2)
puts m.cold(1)
puts m.scaled(-19, 2, 3)
puts rendered('40', '3')
puts rendered('6', '2')
puts REPORT.call({enabled: true, 'data' => {count: '9'}, 'divisor' => '2'}).inspect
puts REPORT.call({}).inspect
puts Params.new({id: 'A'})[:id]
puts Params.new({id: 'B'})[:id]
pipe = Pipeline.new(Sink.new)
upper = UPPER
puts pipe.relay!({message: 'one'}, &upper).inspect
puts pipe.relay!({message: 7}).inspect
puts pipe.relay!({}).inspect
batch = Batch.new
puts batch.forward('first', label: 'empty').inspect
puts batch.forward('again', label: 'empty').inspect
puts batch.forward('two', 3, 4, label: 'args', &upper).inspect
puts batch.forward('three', 5, 6, label: 'args', &upper).inspect
puts batch.pack('a', size: 0).inspect
puts batch.pack('b', size: 0).inspect
puts batch.pair('right').inspect
puts batch.pair('again').inspect
puts batch.pair('left', 'right').inspect
puts batch.pair('left', 'again').inspect
events = []
puts batch.attempt(events, 0)
puts batch.attempt(events, 7)
puts events.inspect
puts batch.recover(0), batch.recover(3)
puts batch.pack('z', label: 'a', size: 0).inspect
puts batch.pack('z', size: 1, label: 'b').inspect
a = counter(10)
b = counter(40)
puts a[0].call(2), b[0].call(3), a[0].call(4)
puts b[1].call, a[1].call
log = []
puts batch.classify(log, 0), batch.classify(log, 1)
puts batch.classify(log, 2), batch.classify(log, 3)
puts log.inspect
puts batch.replace_failure, batch.replace_failure
puts batch.matches('abc'), batch.matches('xyz')
prefix_a = decorate('a')
prefix_b = decorate('b')
puts prefix_a.call('1'), prefix_b.call('2')
increment = accumulator(5)
other = accumulator(20)
puts increment.call(1), other.call(2), increment.call(3)
puts transform(3), transform(5)
puts inline_probe()
with = inline_probe { 7 }
puts with
child = ChildDefault.new
puts child.pick(23).inspect, child.pick(17).inspect
puts child.pick(2, 11).inspect, child.pick(3, 12).inspect
RUBY

PATH='' "$hgb" run "$entry" --runtime blood --profile-out "$profile" > "$work/training"
ruby --disable-gems "$entry" > "$work/ruby"
diff -u "$work/ruby" "$work/training"
ruby --disable-gems -rjson - "$profile" <<'RUBY'
profile = JSON.parse(File.read(ARGV.fetch(0)))
abort 'wrong loop count' unless profile.fetch('backedges') == 8
calls = profile.fetch('observations').to_h { |row| [row.fetch('message'), row] }
abort 'wrong per-call back-edges' unless calls.fetch('sum').fetch('backedges') == 4 && calls.fetch('saved').fetch('backedges') == 2
shapes = profile.fetch('observations').select { |row| row.fetch('message') == 'observe' }.map { |row| row.fetch('shape') }
abort 'wrong shapes' unless calls.fetch('add').fetch('shape') == 'Integer,Integer' && shapes.sort == %w[Integer String]
RUBY
"$hgb" run "$entry" --runtime blood --profile-in "$profile" -o "$exe" > "$work/build"
test ! -s "$work/build"
PATH='' "$exe" --trace > "$work/out" 2> "$work/log"
diff -u "$work/training" "$work/out"
for method in sum saved add rem scale rendered ratio; do grep -q "^native $method " "$work/log"; done
test "$(grep -c '^native <block> ' "$work/log")" = 7
test "$(grep -c '^native <inline> ' "$work/log")" = 12
test "$(grep -c '^native classify ' "$work/log")" = 4
test "$(grep -c '^native replace_failure ' "$work/log")" = 2
test "$(grep -c '^native matches ' "$work/log")" = 2
test "$(grep -c '^native pick ' "$work/log")" = 4
test "$(grep -c '^native super ' "$work/log")" = 2
for method in attempt checked recover; do test "$(grep -c "^native $method " "$work/log")" = 2; done
for method in forward pair; do test "$(grep -c "^native $method " "$work/log")" = 4; done
test "$(grep -c '^native pack ' "$work/log")" = 8
test "$(grep -c '^native relay! ' "$work/log")" = 3
test "$(grep -c '^native deliver ' "$work/log")" = 3
grep -q '^interpret cold ' "$work/log"
test "$(grep -c '^interpret observe ' "$work/log")" = 4

# Change the workload, not the profile. The argument callback runs once even
# on a shape miss. An alias keeps the original body until explicitly rebound.
cat > "$entry" <<'RUBY'
require_relative 'definitions'
m = Meter.new
puts m.add(m.observe('left'), 'right')
puts Meter.new.add(2, 4)
puts m.add(3, 7)
class Meter
  undef :sum
  def sum(n, total)
    puts 'changed'
    n + total
  end
end
puts m.sum(m.observe(4), 8)
puts m.saved(4, 8)
class Meter
  undef :saved
  alias_method :saved, :sum
end
puts m.saved(4, 8)
puts m.rem(-9223372036854775808, -1)
RUBY
compare() {
  ruby --disable-gems "$entry" > "$work/ruby"
  PATH='' "$hgb" run "$entry" --runtime blood > "$work/plain"
  PATH='' "$exe" --trace > "$work/out" 2> "$work/log"
  diff -u "$work/ruby" "$work/plain"
  diff -u "$work/plain" "$work/out"
}
compare
test "$(grep -c '^interpret add ' "$work/log")" = 2
test "$(grep -c '^native add ' "$work/log")" = 1
grep -q '^interpret sum ' "$work/log"
grep -q '^native saved ' "$work/log"
grep -q '^interpret saved ' "$work/log"

# Different request objects share a pure top-level worker only after dispatch.
cat > "$entry" <<'RUBY'
require_relative 'definitions'
puts Meter.new.scaled(17, 1, -3)
puts Meter.new.scaled(31, 0, 0)
puts Meter.new.scaled(45, -2, 0)
puts Meter.new.scaled('untouched', 0, 2)
class Meter
  def scale(x, n, divisor)
    x + 42
  end
end
puts Meter.new.scaled(12, 2, 3)
RUBY
compare
test "$(grep -c '^native scale ' "$work/log")" = 3
test "$(grep -c '^interpret scale ' "$work/log")" = 2
HGB_NATIVE_STATS=1 PATH='' "$exe" > "$work/out" 2> "$work/log"
diff -u "$work/ruby" "$work/out"
grep -Eq '^HGB_NATIVE_CALLS=[0-9]+ 3$' "$work/log"

# A nil or out-of-range argument skips the helper. A replacement must
# receive the converted values once, even with a stale profile.
cat > "$entry" <<'RUBY'
require_relative 'definitions'
puts rendered(' +1_000 ', '10') + '!'
puts rendered('0', '2')
puts rendered('1__2', '0').nil?
puts rendered('1001', '0').nil?
puts rendered('-1', '0').nil?
puts rendered('3', '11').nil?
puts rendered('1', 'bad').nil?
puts rendered(nil, '2').nil?
def ratio(top, bottom)
  puts 'new helper'
  top + bottom
end
puts rendered('4', '3')
RUBY
compare
test "$(grep -c '^native rendered ' "$work/log")" = 8
test "$(grep -c '^interpret rendered ' "$work/log")" = 1
test "$(grep -c '^native ratio ' "$work/log")" = 2
grep -q '^interpret ratio ' "$work/log"

# A native block reads current inputs and respects live [] overrides.
cat > "$entry" <<'RUBY'
require_relative 'definitions'
class Missing
  def [](key)
    puts key
    false
  end
end
puts REPORT.call(Missing.new).inspect
puts Params.new({id: 'request'})[:id]
puts Params.new({'id' => 'string'})['id']
class Params
  def [](key)
    'overridden'
  end
end
puts Params.new({id: 'old'})[:id]
puts REPORT.call({enabled: true, 'data' => {count: 'oops'}, 'divisor' => '0'}).inspect
puts REPORT.call({enabled: true, 'data' => {count: '35'}, 'divisor' => '7'}).inspect
RUBY
compare
test "$(grep -c '^native <block> ' "$work/log")" = 3
test "$(grep -c '^native \[\] ' "$work/log")" = 1
test "$(grep -c '^interpret \[\] ' "$work/log")" = 3
test "$(grep -c '^native ratio ' "$work/log")" = 1

# Dispatch must use the current receiver, block and method table.
cat > "$entry" <<'RUBY'
require_relative 'definitions'
pipe = Pipeline.new(Sink.new)
event = {message: 'LIVE'}
lower = lambda { |s| s.downcase }
reply = pipe.relay!(event, &lower)
puts reply.inspect
puts event[:stage]
class Sink
  def deliver(event, &callback)
    callback.call('changed')
  end
end
upper = lambda { |s| s.upcase }
reply = pipe.relay!({}, &upper)
puts reply
RUBY
compare
test "$(grep -c '^native relay! ' "$work/log")" = 2
test "$(grep -c '^native deliver ' "$work/log")" = 1
grep -q '^interpret deliver ' "$work/log"

# A profile contains argument kinds, not keyword names, defaults or closure values.
cat > "$entry" <<'RUBY'
require_relative 'definitions'
batch = Batch.new
puts batch.pack('x', size: 1, label: 'live').inspect
puts batch.forward('x', 3, label: 'new shape').inspect
c = counter(100)
puts c[0].call(-4), c[1].call
RUBY
compare
grep -q '^interpret forward ' "$work/log"
test "$(grep -c '^native pack ' "$work/log")" = 1
test "$(grep -c '^native <block> ' "$work/log")" = 2
for call in "pack('x', label: 1)" "forward('x', unknown: 1)" "pack('x', size: 0, extra: 1)"; do
  printf "require_relative 'definitions'\nputs Batch.new.%s\n" "$call" > "$entry"
  if PATH='' "$hgb" run "$entry" --runtime blood > "$work/plain" 2> "$work/plain.err"; then exit 1; fi
  if PATH='' "$exe" > "$work/out" 2> "$work/log"; then exit 1; fi
  grep -Eq 'missing keyword|unknown keyword' "$work/log"
  diff -u "$work/plain.err" "$work/log"
done

# Arguments belong to this invocation, not to training or code generation.
cat > "$entry" <<'RUBY'
puts ARGV.length
puts ARGV[0].to_i
puts ARGV[1].to_i
puts ARGV[-1]
puts ARGV[99].to_i
RUBY
args=(' -9_223_372_036_854_775_808end' '+1_23tail' 'two words')
ruby --disable-gems "$entry" "${args[@]}" > "$work/ruby"
PATH='' "$hgb" run "$entry" --runtime blood --profile-out "$work/args.json" -- "${args[@]}" > "$work/plain"
PATH='' "$exe" --trace -- "${args[@]}" > "$work/out" 2> "$work/log"
diff -u "$work/ruby" "$work/plain"
diff -u "$work/ruby" "$work/out"

# A native arithmetic error is terminal, with the same output, source position
# and frame stack as an interpreted error (including the loop's frame).
for call in 'Meter.new.sum(2, 9223372036854775807)' 'Meter.new.rem(3, 0)' \
            'Meter.new.scaled(5, 2, 0)' 'Meter.new.scaled(-9223372036854775808, 1, -1)' \
            "rendered('bad', '9223372036854775808')" "rendered('1', '0')"; do
  printf "require_relative 'definitions'\nputs 'before'\nputs %s\n" "$call" > "$entry"
  if PATH='' "$hgb" run "$entry" --runtime blood > "$work/plain" 2> "$work/plain.err"; then exit 1; fi
  if PATH='' "$exe" > "$work/out" 2> "$work/log"; then exit 1; fi
  diff -u "$work/plain" "$work/out"
  diff -u "$work/plain.err" "$work/log"
  if PATH='' "$exe" --trace > /dev/null 2> "$work/log"; then exit 1; fi
  method=${call%%(*}
  method=${method##*.}
  grep -q "^native ${method/scaled/scale} " "$work/log"
done

# Keep version number, source location, receiver and shape fixed while changing
# the implementation. A stale profile must not bypass the new write.
sed 's/^      total += n$/      puts n/' "$work/definitions.rb" > "$work/changed"
mv "$work/changed" "$work/definitions.rb"
printf "require_relative 'definitions'\nputs Meter.new.sum(3, 0)\n" > "$entry"
compare
grep -q '^interpret sum ' "$work/log"
