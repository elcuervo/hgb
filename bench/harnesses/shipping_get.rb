# The HTTP harness passes the raw path and query as separate arguments.
require_relative '../../examples/apps/shipping/app'

response = APP.call({'REQUEST_METHOD' => 'GET', 'PATH_INFO' => ARGV[0], 'QUERY_STRING' => ARGV[1]})
puts response[0]
puts response[1]['content-type']
puts response[2].join('')
