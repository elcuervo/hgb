# frozen_string_literal: true

require 'tmpdir'
require 'json'
require 'open3'
require 'rubygems' # CSV ships as a bundled gem on Ruby 4.
require 'csv'
require 'stringio'
require 'tempfile'
require 'open-uri'

Dir.mktmpdir('hgb-resources') do |root|
  Dir.mkdir("#{root}/app")
  File.write("#{root}/app/import.rb", <<~'RUBY')
    raise 'verifier evaluated the application'
    class Import
      def upload(client, path)
        client.put_object(body: File.open(path), bucket: 'private-bucket')
      end

      def early(path, cancel)
        file = File.open(path)
        return nil if cancel
        file.close
      end

      def exceptional(pool)
        conn = pool.checkout
        conn.execute('private query')
        pool.checkin(conn)
      end

      def locked(mutex)
        mutex.lock
        raise 'failure'
      end

      def named_lock
        gate = Mutex.new
        gate.lock
        work
      end

      def rescue_handle(path)
        work
      rescue StandardError
        file = File.open(path)
        file.read
      end

      def overwritten(path)
        io = File.open(path)
        io = File.open(path)
        io.close
      end

      def wrong_pool(pool, other_pool)
        conn = pool.checkout
        other_pool.checkin(conn)
      end

      def conditional(path, flag)
        file = File.open(path)
        file.read
      ensure
        file&.close if flag
      end

      def rescued(path)
        io = File.open(path)
        begin
          io.read
        rescue StandardError
          return nil
        end
        io.close
      end

      def scoped(path, pool, mutex)
        mutex.synchronize do
          pool.with_connection do |conn|
            File.open(path) { |file| conn.write(file.read) }
            Tempfile.create('private-report') { |f| f.write('data') }
          end
        end
      end

      def cleaned(path, cancel)
        file = File.open(path)
        copy = file
        return nil if cancel
        copy.read
      ensure
        copy&.close unless copy.nil?
      end

      def checked_in(pool)
        conn = pool.checkout
        conn.execute('private query')
      ensure
        pool.checkin(conn) if conn
      end

      def unlocked(mutex)
        mutex.lock
        begin
          work
        ensure
          mutex.unlock if mutex.owned?
        end
      end

      def iteration(paths)
        paths.each do |path|
          io = File.open(path)
          begin
            next if io.eof?
            break if io.read.empty?
          ensure
            io.close
          end
        end
      end

      def tap_cleanup(path)
        File.open(path).tap do |io|
          begin
            consume(io)
          ensure
            io.close
          end
        end
      end

      def ownership(path, cancel)
        io = File.open(path)
        return io if cancel
        @stream = io
        nil
      end

      def wrapped(path)
        stream = File.open(path)
        { stream: stream, binary: true }
      end

      def factory(path)
        Tempfile.new(path)
      end

      def reader(path)
        io = URI.open(path)
        CSV.new(io, headers: true)
      end

      def table(path)
        CSV.parse(File.open(path), headers: true)
      end

      def bytes(path)
        URI.open(path).read
      end

      def filter(path)
        CSV.new(URI.open(path), headers: true).select { |row| raise 'unexpected row' }
      end

      def parse_rows(path)
        io = URI.open(path)
        CSV.parse(io, headers: true) { |row| io.close }
      end

      def generated(path)
        io = URI.open(path)
        csv = CSV.new(io, headers: true)
        Enumerator.new do |y|
          csv.each { |row| y << row }
        end
      end

      def batched(path)
        io = URI.open(path)
        MaintenanceTasks::BatchCsvCollectionBuilder::BatchCsv.new(
          csv: CSV.new(io, headers: true),
          batch_size: 1
        )
      end

      def counted(path)
        io = URI.open(path, 'Accept' => 'application/json')
        Oj.load(io).count
      rescue IOError
        0
      end

      def cached(source)
        @file ||= Tempfile.new('out').tap do |f|
          f.write(source.read)
          f.close
        end
      end

      def copied(source)
        dest = Tempfile.open('out')
        IO.copy_stream(source, dest)
        dest.close
        dest
      end

      def encoded(query)
        url = BASE + URI.encode(query)
        io = URI.open(url)
        Oj.load(io).count
      rescue OpenURI::HTTPError
        0
      end

      def send_file(file)
        key = file[:name]
        client = Aws::S3::Client.new
        client.put_object key: key, body: File.open(file[:path]), bucket: Settings.bucket
        "#{Settings.bucket}/#{key}"
      end

      def save_response(response, dir)
        enc = response.body.encoding
        dest = Tempfile.open('out', dir, encoding: enc)
        response.copy_to(dest)
        dest.close
        dest
      end

      def arguments(client, path)
        client.put_object(body: File.open(path), bucket: Kernel.raise)
      end

      def wrapped_reader(path)
        Batch.new(csv: CSV.new(URI.open(path)))
      end

      def create_once(key)
        Receipt.transaction do
          return if Receipt.exists?(token: key)
          Receipt.create!(token: key)
        end
      end

      def create_on_miss(key)
        Receipt.find_by(token: key) || Receipt.create!(token: key)
      end

      def initialize_save(key)
        receipt = Receipt.find_or_initialize_by(token: key)
        receipt.save!
      end

      def convenience(user, key)
        user.receipts.find_or_create_by!(token: key)
      end

      def different_keys(key, other)
        Receipt.create!(token: key) unless Receipt.exists?(token: other)
      end

      def different_models(key)
        Refund.create!(token: key) unless Receipt.exists?(token: key)
      end

      def guarded(user, key)
        user.with_lock do
          Receipt.create!(token: key) unless Receipt.exists?(token: key)
        end
      end

      def serial(key)
        Receipt.transaction(isolation: :serializable) do
          Receipt.create!(token: key) unless Receipt.exists?(token: key)
        end
      end

      def index_backed(key)
        Receipt.create_or_find_by!(token: key)
        Receipt.upsert(token: key)
      end

      def stale(row)
        prior = row.total
        row.with_lock do
          row.update!(total: prior + 1)
        end
      end

      def released(row)
        prior = row.with_lock { row.total }
        row.with_lock { row.update!(total: prior + 1) }
      end

      def late_guard(row)
        return if row.processed?
        row.with_lock { row.update!(processed: true) }
      end

      def guarded_snapshot(row)
        row.with_lock do
          prior = row.total
          row.update!(total: prior + 1)
        end
      end

      def pessimistic(row)
        Receipt.transaction do
          row.lock!
          prior = row.total
          row.update!(total: prior + 1)
        end
      end

      def locked_find(id)
        Receipt.transaction do
          row = Receipt.lock.find(id)
          prior = row.total
          row.update!(total: prior + 1)
        end
      end

      def outer_transaction(row)
        Receipt.transaction do
          prior = row.with_lock { row.total }
          row.update!(total: prior + 1)
        end
      end

      def different_rows(row, other)
        prior = row.total
        row = other
        row.with_lock { row.update!(total: prior + 1) }
      end

      def rechecked(row)
        return if row.processed?
        row.with_lock do
          return if row.processed?
          row.update!(processed: true)
        end
      end
    end
  RUBY
  output, err, status = Open3.capture3({ 'PATH' => '' }, File.expand_path(ARGV.fetch(0)), 'verify', root, '--bugs', '--json', '--runtime', 'blood')
  raise "#{output}\n#{err}" unless status.success?
  report = JSON.parse(output)
  raise report.inspect unless report.fetch('issues').empty?
  by_kind = report.fetch('findings').group_by { |f| f.fetch('kind') }
  expected = {
    'resource-lifetime' => %w[upload early exceptional locked named_lock rescue_handle overwritten wrong_pool conditional rescued
                              reader table bytes filter parse_rows wrapped_reader generated batched counted cached copied arguments
                              encoded send_file save_response],
    'check-then-insert' => %w[create_once create_on_miss initialize_save convenience],
    'stale-write' => %w[stale released late_guard]
  }
  expected.each do |kind, methods|
    findings = by_kind.fetch(kind)
    raise findings.inspect unless findings.map { |f| f.fetch('method') }.sort == methods.sort
    raise 'exposed private data' if findings.to_json.include?('private')
  end
  resources = by_kind['resource-lifetime'].to_h { |f| [f.fetch('method'), f] }
  # Compare the reduced stream model with CSV itself, never the application.
  %w[bytes filter parse_rows generated].each do |name|
    finding = resources.fetch(name)
    raise finding.inspect unless finding.fetch('verdict') == 'COUNTEREXAMPLE'
    buffer = OpenURI::Buffer.new
    buffer << ('x' * (finding.fetch('inputs').first - 1) + "\n")
    io = buffer.io
    io.rewind
    raise finding.inspect unless io.is_a?(Tempfile)
    if name == 'bytes'
      raise finding.inspect unless io.read.bytesize == finding.fetch('inputs').first
    elsif name == 'filter'
      rows = CSV.new(io, headers: true).select { raise 'unexpected row' }
      raise finding.inspect unless rows == []
    elsif name == 'generated'
      csv = CSV.new(io, headers: true)
      rows = Enumerator.new { |y| csv.each { |row| y << row } }.to_a
      raise finding.inspect unless rows == []
    else
      CSV.parse(io, headers: true) { io.close }
    end
    raise finding.inspect if io.closed?
    io.close!
  end
  io = StringIO.new("key\nvalue\n")
  reader = CSV.new(io, headers: true)
  raise resources.inspect unless resources.fetch('reader')['verdict'] == 'PROVED' && !io.closed?
  reader.close
  raise resources.inspect unless io.closed?
  io = StringIO.new("key\nvalue\n")
  CSV.parse(io, headers: true)
  raise resources.inspect unless resources.fetch('table')['verdict'] == 'PROVED' && io.closed?
  # The maintenance_tasks 2.17.0 value type, independent of Rails.
  batch = Struct.new(:csv, :batch_size, keyword_init: true)
  io = StringIO.new("key\nvalue\n")
  result = batch.new(csv: CSV.new(io, headers: true), batch_size: 1)
  raise resources.inspect unless resources.fetch('batched')['verdict'] == 'PROVED' && !io.closed?
  result.csv.close
  raise resources.inspect unless io.closed?

  # Exercise the borrowed-input protocol with the standard JSON reader.
  counted = resources.fetch('counted')
  io = StringIO.new('[]')
  raise counted.inspect unless counted.values_at('verdict', 'inputs') == ['COUNTEREXAMPLE', [io.size]]
  raise counted.inspect unless JSON.load(io).count.zero? && !io.closed?
  io.close

  encoded = resources.fetch('encoded')
  raise encoded.inspect unless encoded['verdict'] == 'PROVED'
  # The installed URI determines which prefix is runnable. Never fetch a URL.
  begin
    url = 'prefix/' + URI.encode('item')
    raise encoded.inspect unless url == 'prefix/item'
  rescue NoMethodError => e
    raise unless e.receiver == URI && e.name == :encode && encoded.fetch('trace').first.include?('NoMethodError')
  end

  # Reduce the parameter converter to its File branch. Check both an
  # already-open input and a file the converter actually has to reopen.
  upload = resources.fetch('send_file')
  raise upload.inspect unless upload['verdict'] == 'COUNTEREXAMPLE'
  path = File.join(root, 'body')
  File.binwrite(path, 'x' * upload.fetch('inputs').first)
  file = File.open(path)
  [false, true].each do |closed|
    file.close if closed
    opened = []
    body = file.closed? ? File.open(file.path, 'rb').tap { |io| opened << io } : file
    IO.copy_stream(body, StringIO.new)
    opened.each(&:close)
    raise upload.inspect unless body.closed? == closed
  end

  # Exercise the memory-buffer branch of response copy_to. The file size
  # limit and signal disposition must not affect other checks.
  copy = resources.fetch('save_response')
  raise copy.inspect unless copy['verdict'] == 'COUNTEREXAMPLE'
  _, err, status = Open3.capture3(RbConfig.ruby, '-rtempfile', '-rstringio', '-e', <<~'RUBY', *copy.fetch('inputs').map(&:to_s))
    bytes, limit = ARGV.map(&:to_i)
    source = StringIO.new('x'.b * bytes)
    dest = Tempfile.open('out', encoding: source.external_encoding)
    bounds = Process.getrlimit(:FSIZE)
    Signal.trap('XFSZ', 'IGNORE')
    Process.setrlimit(:FSIZE, limit, bounds.last)
    begin
      begin
        IO.copy_stream(source, dest)
      ensure
        source.close
      end
    rescue Errno::EFBIG
      raise unless source.closed? && !dest.closed? && dest.stat.size.zero?
    else
      raise 'copy completed despite file size limit'
    ensure
      Process.setrlimit(:FSIZE, *bounds)
      dest.close!
    end
  RUBY
  raise "#{copy.inspect}\n#{err}" unless status.success?

  %w[cached copied].each do |name|
    finding = resources.fetch(name)
    source = StringIO.new('x')
    source.close
    dest = name == 'cached' ? Tempfile.new('out') : Tempfile.open('out')
    begin
      if name == 'cached'
        dest.tap { |f| f.write(source.read); f.close }
      else
        IO.copy_stream(source, dest)
        dest.close
      end
      raise 'expected a read failure'
    rescue IOError
      raise finding.inspect if dest.closed? || finding.values_at('verdict', 'inputs') != ['COUNTEREXAMPLE', [dest.size]]
    ensure
      dest.close!
    end
  end

  finding = resources.fetch('arguments')
  calls = 0
  consume = ->(**) { calls += 1 }
  begin
    consume.call(body: (io = File.open(__FILE__)), bucket: Kernel.raise)
  rescue RuntimeError
    raise finding.inspect if io.closed? || calls != 0 || finding.values_at('verdict', 'inputs') != ['COUNTEREXAMPLE', [calls]]
  ensure
    io.close
  end

  reviews = resources.except('reader', 'table', 'bytes', 'filter', 'parse_rows', 'generated', 'batched', 'counted',
                             'cached', 'copied', 'arguments', 'encoded', 'send_file', 'save_response')
  raise reviews.inspect unless reviews.values.all? { |f| f.fetch('verdict') == 'REVIEW' }
  { 'upload' => 'normal exit', 'early' => 'early return', 'exceptional' => 'exceptional exit',
    'locked' => 'unlock', 'wrong_pool' => 'checkin', 'rescued' => 'early return' }.each do |name, reason|
    raise resources.fetch(name).inspect unless resources.fetch(name).fetch('detail').include?(reason)
  end
  raise resources.inspect unless resources.fetch('exceptional').fetch('trace').any? { |s| s.include?('execute raises') }
  races = (by_kind['check-then-insert'] + by_kind['stale-write']).to_h { |f| [f.fetch('method'), f] }
  races.each do |method, finding|
    trace = finding.fetch('trace')
    raise finding.inspect unless trace.map { |s| s[/^L\d+ ([AB]) /, 1] }.sort == %w[A A B B]
    if %w[initialize_save convenience late_guard].include?(method)
      raise finding.inspect unless finding.fetch('verdict') == 'REVIEW'
    else
      raise finding.inspect unless finding.fetch('verdict') == 'COUNTEREXAMPLE' && finding.fetch('inputs') == [1]
    end
  end
  raise races.inspect unless races['create_once']['trace'].last.include?('rows = 2')
  raise races.inspect unless races['stale']['trace'].last.include?('version 0 over version 1')
  raise races.inspect unless races['released']['detail'].include?('lock ends')

  Dir.mkdir("#{root}/db")
  File.write("#{root}/db/schema.rb", <<~'RUBY')
    raise 'must never load the schema'
    ActiveRecord::Schema[8.1].define do
      create_table "events" do |t|
        t.string "code", null: false
        t.integer "tenant", null: false
        t.string "alias"
        t.index ["tenant", "code"], unique: true
        t.index ["alias"], unique: true
        t.index ["code"], unique: true, where: "active"
        t.index "lower(code)", unique: true
      end
    end
  RUBY
  File.write("#{root}/app/keys.rb", <<~'RUBY')
    def indexed(key)
      Event.find_or_create_by!(code: key, tenant: 1)
    end
    def association(user, key)
      user.events.find_or_create_by(tenant: 1, code: key)
    end
    def partial_key(key)
      Event.find_or_create_by!(code: key)
    end
    def nullable(key)
      Event.find_or_create_by!(alias: key)
    end
    def different_table(key)
      Other.find_or_create_by!(code: key, tenant: 1)
    end
  RUBY
  scan = lambda do |path, *args|
    env = args.empty? ? {} : { 'PATH' => '', 'HGB_RAILS_RUBY' => '/no/ruby' }
    output, err, status = Open3.capture3(env, File.expand_path(ARGV.fetch(0)), 'verify', path, '--bugs', '--json', *args)
    raise "#{output}\n#{err}" unless status.success?
    JSON.parse(output)
  end
  [scan.call("#{root}/app"), scan.call(root, '--runtime', 'blood'), scan.call("#{root}/app/", '--runtime', 'blood')].each do |result|
    keys = result.fetch('findings').select { |f| f['file'] == 'keys.rb' }
    unique, suspect = keys.partition { |f| f['verdict'] == 'PROVED' && f['kind'] == 'unique-index' }
    raise keys.inspect unless unique.map { |f| f['method'] }.sort == %w[association indexed]
    raise unique.inspect unless unique.all? { |f| f['trace'].join.include?('db/schema.rb:7') }
    raise keys.inspect unless suspect.map { |f| f['method'] }.sort == %w[different_table nullable partial_key]
    raise suspect.inspect unless suspect.all? { |f| f['kind'] == 'check-then-insert' }
  end
  File.rename("#{root}/db/schema.rb", "#{root}/db/other.rb")
  File.symlink('other.rb', "#{root}/db/schema.rb")
  linked = scan.call(root, '--runtime', 'blood')
  raise linked.inspect unless linked['skipped'].any? { |s| s.start_with?('db/schema.rb:') } &&
                              linked['findings'].none? { |f| f['kind'] == 'unique-index' }
end
