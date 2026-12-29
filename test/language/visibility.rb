# frozen_string_literal: true

require 'open3'
require 'tmpdir'
require 'rbconfig'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-visibility') do |dir|
  before = File.join(dir, 'before.rb')
  after = File.join(dir, 'after.rb')
  source = <<~'RUBY'
    def add_gift(items)
      basket = items.dup
      basket << 9
      basket.length
    end
    cart = [3, 7]
    puts add_gift(cart)
    p cart
  RUBY
  File.write(before, source)
  File.write(after, source.sub('items.dup', 'items'))
  run = lambda do |*args|
    text, status = Open3.capture2e(*args)
    raise text unless status.success?
    text
  end
  { before => ['basket (copy)', "3\n[3, 7]\n"], after => ['basket (aliases items)', "3\n[3, 7, 9]\n"] }.each do |file, (storage, expected)|
    effects = run.call(hgb, '--inspect', file, '--effects')
    raise effects unless effects.include?(storage) && effects.include?('<main> → add_gift:3')
    raise effects unless run.call(RbConfig.ruby, file) == expected
    raise effects unless run.call(hgb, '--diff', file).include?('native output matches CRuby')
  end
  ownership = run.call(hgb, '--inspect', after, '--ownership')
  raise ownership unless ownership.include?('cart → add_gift.items')
  raise ownership unless run.call(hgb, '--inspect', '--ownership', after) == ownership
  File.write(before, "def old_price(n)\n  n * 10\nend\n" + source)
  unlinked = run.call(hgb, '--inspect', before, '--ownership')
  raise unlinked unless unlinked.include?('old_price → no call from main') && !unlinked.include?('add_gift → no call from main')
  raise unlinked unless run.call(RbConfig.ruby, before) == "3\n[3, 7]\n"
  File.write(before, source)
  diff = run.call(hgb, '--semantic-diff', before, after)
  raise diff unless diff.include?('basket (copy)') && diff.include?('basket (aliases items)') && !diff.include?('stdout')
  File.write(after, "def price(quantity)\n  quantity * (6 * 7)\nend\nputs price(3)\n")
  passes = run.call(hgb, '--inspect', after, '--optimizations')
  raise passes unless passes.include?('6 × 7 → 42') && run.call(RbConfig.ruby, after) == "126\n"
end
