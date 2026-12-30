#!/usr/bin/env bash
set -eu
hgb=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
unset RUBYLIB BUNDLE_GEMFILE GEM_PATH
export GEM_HOME="$work/bundle"
export HGB_APP_RUBY=/missing HGB_JRUBY=/missing HGB_RAILS_RUBY=/missing
mkdir -p "$work/config" "$GEM_HOME/gems/parts-1.2/lib" "$GEM_HOME/gems/parts-2.0/lib"
touch "$work/Gemfile"
cat > "$work/Gemfile.lock" <<'EOF'
GEM
  remote: https://rubygems.org/
  specs:
    parts (1.2)
      helper (~> 1)
EOF
cat > "$work/config/boot.rb" <<'EOF'
ENV['BUNDLE_GEMFILE'] ||= File.expand_path('../Gemfile', __dir__)
require 'bundler/setup'
EOF
cat > "$GEM_HOME/gems/parts-1.2/lib/parts.rb" <<'EOF'
require_relative 'values'
module Parts
  def self.label
    Values::LABEL
  end
end
EOF
cat > "$GEM_HOME/gems/parts-1.2/lib/values.rb" <<'EOF'
require 'parts'
module Parts
  module Values
    LABEL = [
      2, nil, # nil is omitted
      5, 'a',
    ].compact.join('.')
  end
end
EOF
echo "puts 'wrong release'" > "$GEM_HOME/gems/parts-2.0/lib/parts.rb"
cat > "$work/config/main.rb" <<'EOF'
require_relative 'boot'
puts require('parts')
puts require('parts.rb')
puts Parts.label
require 'pathname'
puts Pathname.new(__dir__).join('../Gemfile').exist?
class Item
  def initialize(n)
    @n = n
  end
  def amount(free)
    return 0 if free
    @n * 3
  end
end
class Order < Item
end
order = Order.new(7)
puts order.amount(false)
puts order.amount(true)
EOF
PATH='' "$hgb" run "$work/config/main.rb" --runtime blood > "$work/output"
printf 'true\nfalse\n2.5.a\ntrue\n21\n0\n' | diff -u - "$work/output"
cat > "$work/config/environment.rb" <<'EOF'
require_relative 'boot'
require 'parts'
EOF
if PATH='' "$hgb" rails "$work" --runtime blood 2> "$work/errors"; then exit 1; fi
grep -F 'uninitialized constant Rails' "$work/errors"
echo "require 'absent'" >> "$GEM_HOME/gems/parts-1.2/lib/values.rb"
if PATH='' "$hgb" rails "$work" --runtime blood 2> "$work/errors"; then exit 1; fi
grep -F "values.rb:10:1: cannot load feature 'absent'" "$work/errors"
grep -F 'config/environment.rb:2' "$work/errors"
if PATH='' "$hgb" rails "$work" --runtime blood -- runner; then exit 1; fi
cat > "$work/stdlib.rb" <<'EOF'
require 'securerandom'
require 'thread'
puts SecureRandom.hex(12)
puts SecureRandom.uuid
puts Thread.main == Thread.current
module Test
  module Engines
    def using?(engine = RUBY_ENGINE)
      engine == 'hgb'
    end
  end
  extend Engines
  CHOICE = case
           when using?('ruby')
             require 'ruby-only'
           when using?
             ::Object.new.freeze
           else
             require 'unsupported'
           end
end
puts Test::CHOICE.frozen?
module Command
  class << self
    def cost(unit:, multiplier: 3)
      if unit == 0
        return 1
      end
      unit * multiplier
    end
  end
end
puts Command.cost(unit: 0)
puts Command.cost(unit: 7)
puts Command.cost(multiplier: 5, unit: 6)
EOF
PATH='' "$hgb" run "$work/stdlib.rb" --runtime blood > "$work/output"
sed -n '1p' "$work/output" | grep -Eq '^[a-f0-9]{24}$'
sed -n '2p' "$work/output" | grep -Eq '^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$'
printf 'true\ntrue\n1\n21\n30\n' | diff -u - <(tail -n +3 "$work/output")
cat > "$work/clock.rb" <<'EOF'
start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
finish = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
puts start.is_a?(Integer)
puts start.positive?
puts finish >= start
EOF
PATH='' "$hgb" run "$work/clock.rb" --runtime blood > "$work/output"
ruby --disable-gems "$work/clock.rb" > "$work/ruby"
diff -u "$work/ruby" "$work/output"
cat > "$work/rescue.rb" <<'EOF'
begin
  require_relative 'config/environment'
rescue LoadError
  puts 'missing'
end
begin
  require_relative 'config/environment'
rescue LoadError => e
  puts 'retried'
end
EOF
PATH='' "$hgb" run "$work/rescue.rb" --runtime blood > "$work/output"
printf 'missing\nretried\n' | diff -u - "$work/output"
echo 'this_method_does_not_exist' > "$work/config/environment.rb"
if PATH='' "$hgb" run "$work/rescue.rb" --runtime blood 2> "$work/errors"; then exit 1; fi
grep -F 'this_method_does_not_exist' "$work/errors"
cat > "$work/loops.rb" <<'EOF'
def product(n)
  total = 1
  while n.positive? do
    total *= n
    n -= 1
  end
  total
end
def distance(n)
  return -n if n.negative?
  n
end
puts 'factorial: ' + product(4).to_s
puts product(0)
n = -3
until n.zero?
  puts distance(n)
  n += 1
end
EOF
PATH='' "$hgb" run "$work/loops.rb" --runtime blood > "$work/output"
printf 'factorial: 24\n1\n3\n2\n1\n' | diff -u - "$work/output"
if [ "$#" = 3 ]; then
  export GEM_HOME=$3
  export BUNDLE_GEMFILE="$2/Gemfile"
  cat > "$work/versions.rb" <<'EOF'
require 'bundler/setup'
require 'rails/version'
require 'active_record/version'
require 'active_support/version'
puts Rails.version
puts ActiveRecord.version
puts ActiveSupport.version
require 'concurrent/utility/engine'
puts Concurrent.on_cruby?
puts Concurrent.on_jruby?
require 'concurrent/map'
cache = Concurrent::Map.new
cache['answer'] = 42
puts cache.get('answer')
puts cache.size
puts cache.key?('missing')
cache.put('answer', 7)
puts cache['answer']
require 'active_support/core_ext/module/delegation'
puts ActiveSupport::Delegation::RESERVED_METHOD_NAMES.include?('while')
puts ActiveSupport::Delegation::RESERVED_METHOD_NAMES.include?('price')
require 'active_support/core_ext/hash/deep_merge'
puts Hash.new.deep_merge?(Hash.new)
require 'concurrent/hash'
puts Concurrent::ThreadSafe::Util::MAX_INT
h = Concurrent::Hash.new
h['item'] = 27
puts h['item']
require 'i18n/exceptions'
problem = I18n::InvalidLocale.new(:test)
puts problem.locale
puts problem.message
puts I18n::MissingTranslation::Base::PERMITTED_KEYS.include?(:scope)
EOF
  PATH='' "$hgb" run "$work/versions.rb" --runtime blood --trace > "$work/output"
  printf '8.1.4.1\n8.1.4.1\n8.1.4.1\nfalse\nfalse\n42\n1\nfalse\n7\ntrue\nfalse\ntrue\n4611686018427387903\n27\ntest\n:test is not a valid locale\ntrue\n' | diff -u - "$work/output"
fi
