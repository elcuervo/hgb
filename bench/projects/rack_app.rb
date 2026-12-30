require 'bundler/setup'
require 'rack'
require_relative 'quote'

APP = lambda do |env|
  request = Rack::Request.new(env)
  headers = { 'content-type' => 'text/plain' }
  match = %r{\A/deposits/(\d+)\z}.match(request.path_info)
  next [404, headers, ['not found']] unless request.get? && match

  result = quote(match[1], request.params['months'])
  [result ? 200 : 422, headers, [result || 'invalid']]
end

require_relative 'requests'
