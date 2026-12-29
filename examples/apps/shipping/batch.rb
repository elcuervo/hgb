# Exercise the same Rack application on both runtimes without a web server.
require_relative 'app'
paths = ['/health', '/quote', '/quote', '/quote', '/missing']
queries = ['', 'zone=local', 'zone=national', 'zone=other', '']
i = 0
while i < 100
  route = i % paths.length
  response = APP.call({'REQUEST_METHOD' => 'GET', 'PATH_INFO' => paths[route], 'QUERY_STRING' => queries[route]})
  puts response[0]
  puts response[1]['content-type']
  puts response[2].join('')
  i += 1
end
