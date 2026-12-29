# frozen_string_literal: true

# Trusted examples only. Both adapters launch one interpreter per HTTP request.
require 'json'
require 'net/http'
require 'open3'
require 'rbconfig'
require 'socket'

abort "usage: ruby --disable-gems #{$PROGRAM_NAME} HGB NEW_OUTPUT_DIR" unless ARGV.size == 2
abort 'run with CRuby 4' unless RUBY_ENGINE == 'ruby' && RUBY_VERSION.start_with?('4.')

HOST = '127.0.0.1'
RUNS = Integer(ENV.fetch('HGB_HTTP_RUNS', '15'))
WARMUPS = Integer(ENV.fetch('HGB_HTTP_WARMUPS', '3'))
abort 'expected positive runs and nonnegative warmups' unless RUNS.positive? && WARMUPS >= 0

ROUTES = {
  '/health' => ['200', 'ok'],
  '/quote?zone=local' => ['200', 'USD 5.00'],
  '/quote?zone=national' => ['200', 'USD 12.00'],
  '/quote?zone=other' => ['400', 'expected zone=local or zone=national'],
  '/missing' => ['404', 'not found']
}.freeze
REASONS = { '200' => 'OK', '400' => 'Bad Request', '404' => 'Not Found' }.freeze

def shipping_get(command, target)
  path, _, query = target.partition('?')
  Open3.popen3(*command, path, query, pgroup: true) do |input, output, errors, child|
    input.close
    # The driver writes three short lines. Never wait indefinitely on a broken worker.
    unless child.join(5)
      begin
        Process.kill('KILL', -child.pid)
      rescue Errno::ESRCH
        # Exited between the deadline and the signal.
      end
      raise "#{command.first} #{target}: worker timed out"
    end
    err = errors.read
    raise "#{command.first} #{target}: #{child.value}: #{err}" unless child.value.success? && err.empty?

    fields = output.readlines(chomp: true)
    raise "#{command.first} #{target}: invalid response #{fields.inspect}" unless fields.size == 3

    fields
  end
end

def serve(socket, command)
  socket.timeout = 5
  request = socket.gets("\r\n\r\n", 4096)
  target = request&.slice(/\AGET (\S+) HTTP\/1\.1\r\n/, 1)
  raise 'unexpected benchmark request' unless ROUTES.key?(target) && request.end_with?("\r\n\r\n")

  status, type, body = shipping_get(command, target)
  socket.write("HTTP/1.1 #{status} #{REASONS.fetch(status)}\r\nContent-Type: #{type}\r\n" \
               "Content-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
ensure
  socket.close
end

def with_server(command)
  TCPServer.open(HOST, 0) do |listener|
    client = Net::HTTP.new(HOST, listener.local_address.ip_port, nil) # Ignore proxy settings.
    client.max_retries = 0
    client.open_timeout = client.write_timeout = client.read_timeout = 10
    worker = Thread.new do
      loop { serve(listener.accept, command) }
    rescue IOError
      raise unless listener.closed?
    end
    begin
      yield client
    ensure
      listener.close
      worker.value
    end
  end
end

def round_trip_times(name, client)
  ROUTES.map do |target, expected|
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
    response = client.get(target, 'Connection' => 'close')
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) - start
    actual = [response.code, response.body]
    unless actual == expected && response['Content-Type'] == 'text/plain; charset=utf-8'
      raise "#{name} #{target}: got #{actual.inspect} (#{response['Content-Type'].inspect}), expected #{expected.inspect} (text/plain; charset=utf-8)"
    end
    elapsed
  end
end

def median(sorted)
  (sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2]).fdiv(2)
end

hgb, output = ARGV.map { |path| File.expand_path(path) }
Dir.mkdir(output, 0o700)
driver = File.join(__dir__, 'shipping_get.rb')
samples = { 'hgb' => [], 'CRuby' => [] }
with_server([hgb, 'run', driver, '--runtime', 'blood', '--']) do |blood|
  with_server([RbConfig.ruby, '--disable-gems', driver]) do |ruby|
    order = [['hgb', blood], ['CRuby', ruby]]
    order.each { |name, client| round_trip_times(name, client) } # Readiness and preflight.
    (WARMUPS + RUNS).times do |i|
      order.each do |name, client|
        times = round_trip_times(name, client)
        samples.fetch(name) << times if i >= WARMUPS
      end
      order.reverse!
    end
  end
end

report = { ruby: RUBY_DESCRIPTION, warmups: WARMUPS, runs: RUNS, targets: ROUTES.keys, request_ns: samples }
File.write(File.join(output, 'results.json'), JSON.pretty_generate(report))
puts RUBY_DESCRIPTION
puts "Loopback HTTP, one process per GET, #{WARMUPS} warmups, #{RUNS} measured rounds of #{ROUTES.size} GETs each"
printf "%-16s %12s %12s %14s\n", 'Interpreter', 'median ms', 'p95 ms', 'median req/s'
samples.each do |name, rounds|
  times = rounds.flatten.sort!
  p95 = times[(times.size * 95 - 1) / 100]
  rates = rounds.map { |times_ns| times_ns.size * 1e9 / times_ns.sum }.sort!
  printf "%-16s %12.3f %12.3f %14.1f\n", name, median(times) / 1e6, p95 / 1e6, median(rates)
end
