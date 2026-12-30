require 'rack/mock'

client = Rack::MockRequest.new(APP)
cases = [
  ['/deposits/10000?months=12', 200, '10618'],
  ['/deposits/250000?months=360', 200, '1505623'],
  ['/deposits/100?months=1', 200, '101'],
  ['/deposits/10000?months=0', 422, 'invalid'],
  ['/missing', 404, nil]
]

# Exercise each route before timing. Keep each framework's own 404 body.
expected = cases.map do |path, status, body|
  response = client.get(path)
  result = [response.status, response['content-type'], response.body]
  raise "#{path}: #{result.inspect}" unless response.status == status && (!body || response.body == body)
  puts [path, *result].inspect
  result
end

rounds = 20
timer = ENV['HGB_REQUEST_NS']
start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) if timer
rounds.times do
  cases.each_with_index do |(path, _, _), index|
    response = client.get(path)
    result = [response.status, response['content-type'], response.body]
    raise "#{path}: inconsistent response #{result.inspect}" unless result == expected[index]
  end
end
if timer
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) - start
  warn "HGB_REQUEST_NS=#{elapsed} #{rounds * cases.size}"
end
