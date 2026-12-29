# frozen_string_literal: true

# Opt-in integration check. Run only on a trusted checkout: unlike `hgb verify`,
# this test executes the selected upstream Ruby declarations.
require 'active_record'
require 'prism'
require 'open3'
require 'json'
require_relative '../../host/rails/replay'

root = File.expand_path(ARGV.fetch(0))
file = File.join(root, 'app/models/conversation.rb')
source = Prism.parse_file(file)
abort 'could not parse Chatwoot Conversation' unless source.success?
model = source.value.statements.body.grep(Prism::ClassNode).find { |c| c.constant_path.slice == 'Conversation' }
body = model.body.body
status_enum = body.grep(Prism::CallNode).find { |c| c.name == :enum && c.arguments.arguments.first.slice == ':status' }
toggle = body.grep(Prism::DefNode).find { |m| m.name == :toggle_status }

ActiveRecord::Base.establish_connection(adapter: 'sqlite3', database: ':memory:')
ActiveRecord::Base.connection.create_table(:conversations) { |t| t.integer :status, default: 0, null: false }
class Conversation < ActiveRecord::Base; end
[status_enum, toggle].each { |node| Conversation.class_eval(node.slice, file, node.location.start_line) }

hgb = ENV['HGB_BIN'] || File.expand_path('../../hgb', __dir__)
cmd = [hgb, 'verify', root, '--actions', 'toggle_status', '--json']
out, status = Open3.capture2(*cmd, '--terminal', 'Conversation.status=resolved')
abort "expected a violation: #{out}" unless status.exitstatus == 1
result = JSON.parse(out).fetch('results').fetch(0)
record = Conversation.create!
Hgb.replay!(result, 'toggle_status' => -> { record.toggle_status }) { record.reload.status }
puts "Replayed with Active Record #{ActiveRecord.version}: #{([result['initial']] + result['trace'].map { |s| s['after'] }).join(' -> ')}"

out, status = Open3.capture2(*cmd, '--forbid', 'Conversation.status=snoozed')
abort "expected a proof: #{out}" unless status.success?
puts JSON.parse(out).fetch('results').fetch(0).fetch('detail')
