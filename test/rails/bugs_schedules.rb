# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-schedules') do |dir|
  hgb = File.expand_path(ARGV.fetch(0))
  env = { 'PATH' => '', 'HGB_RAILS_RUBY' => '/no/ruby', 'HGB_RAILS_FRONTEND' => '/no/prism' }
  Dir.mkdir("#{dir}/app")
  Dir.mkdir("#{dir}/db")
  schema = <<~'RUBY'
    ActiveRecord::Schema[8.1].define(version: 1) do
      create_table 'entries', force: :cascade do |t|
        t.integer 'owner_id', null: false
        t.string 'code', null: false
        t.string 'status'
        t.index ['code'], name: 'by_code'
      end
    end
  RUBY
  File.write("#{dir}/db/schema.rb", schema)
  File.write("#{dir}/app/models.rb", <<~'RUBY')
    class Owner
      has_many :events, class_name: 'Audit::Entry', foreign_key: :owner_id
    end
    class Audit::Entry
      self.table_name = 'entries'
      def finish
        return if status.present?
        update!(status: 'completed')
      end
    end
  RUBY
  File.write("#{dir}/app/import.rb", <<~'RUBY')
    class Import
      include Interactor
      def insert(owner, code)
        owner.events.find_or_create_by!(code: code)
      end
      def check(code)
        row = Entry.find_by(code: code)
        context.fail! if row.nil?
        row.title
      end
    end
  RUBY
  scan = lambda do
    raw, err, status = Open3.capture3(env, hgb, 'verify', dir, '--bugs', '--runtime', 'blood', '--json')
    raise "#{err}\n#{raw}" unless status.success?
    JSON.parse(raw).fetch('findings').to_h { |f| [f.fetch('method'), f] }
  end
  results = scan.call
  insert = results.fetch('insert')
  raise insert.inspect unless insert['verdict'] == 'COUNTEREXAMPLE' && insert['trace'].join.include?('models.rb:2')
  # Suspend the actual Ruby operations after each miss, before either insert.
  rows = {}
  writes = insert.fetch('inputs').map do |id|
    Fiber.new do
      next if rows.value?('key')
      Fiber.yield
      rows[id] = 'key'
    end
  end
  writes.each(&:resume)
  writes.each(&:resume)
  raise insert.inspect unless rows.values == %w[key key]
  stale = results.fetch('finish')
  raise stale.inspect unless stale['verdict'] == 'COUNTEREXAMPLE'
  history = [nil]
  finish = lambda do
    Fiber.new do
      next if history.last
      Fiber.yield history.size - 1
      history << 'completed'
    end
  end
  a, b = finish.call, finish.call
  first, second = stale.fetch('inputs')
  raise stale.inspect unless [a.resume, b.resume] == [first, first]
  a.resume
  raise stale.inspect unless history.fetch(second) && finish.call.resume.nil?
  b.resume
  raise stale.inspect unless history == [nil, 'completed', 'completed']
  proof = results.fetch('check')
  raise proof.inspect unless proof['verdict'] == 'PROVED' && proof['trace'].last.include?('nil excluded')
  check = lambda do |row|
    raise KeyError if row.nil?
    row.title
  end
  begin
    check.call(nil)
    raise proof.inspect
  rescue KeyError
    raise proof.inspect unless check.call(Struct.new(:title).new('present')) == 'present'
  end
  File.write("#{dir}/db/schema.rb", schema.sub("name: 'by_code'", "unique: true, where: 'active'"))
  raise 'partial index cannot validate the schedule' unless scan.call.fetch('insert')['verdict'] == 'REVIEW'
end
