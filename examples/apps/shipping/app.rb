# A flat-rate shipping API. Only the documented query strings are accepted.
class Shipping
  def call(env)
    headers = {'content-type' => 'text/plain; charset=utf-8'}
    if env['REQUEST_METHOD'] != 'GET'
      headers['allow'] = 'GET'
      return [405, headers, ['method not allowed']]
    end
    path = env['PATH_INFO']
    return [200, headers, ['ok']] if path == '/health'
    return [404, headers, ['not found']] if path != '/quote'

    query = env['QUERY_STRING']
    return [200, headers, ['USD ', '5.00']] if query == 'zone=local'
    return [200, headers, ['USD ', '12.00']] if query == 'zone=national'
    [400, headers, ['expected zone=local or zone=national']]
  end
end

APP = Shipping.new
