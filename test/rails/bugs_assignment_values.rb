# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-assignment-values') do |root|
  source = <<~'RUBY'
    module Box; end
    Box::Payload = ::Array
    Box::Missing = [1][1]

    class Packet
      def update(params)
        result = (@flag = true, @id = params[:id])
        [@flag, @id, result[1], result[2]]
      end

      def steps
        n = 1
        values = (n += 1), n *= 3
        8 / (n - 6)
      end

      def arguments(items)
        a = collect 1, 2
        b = self.collect *items, 2
        c = 1, *items + [2]
        [a[2], b[2], c[2]]
      end
    end
  RUBY
  file = File.join(root, 'packet.rb')
  File.write(file, source)
  env = { 'PATH' => '', 'HGB_RAILS_FRONTEND' => '/no/prism', 'HGB_RAILS_RUBY' => '/no/ruby' }
  out, err, status = Open3.capture3(env, File.expand_path(ARGV.fetch(0)), 'verify', file, '--bugs', '--runtime', 'blood', '--json')
  raise "#{out}\n#{err}" unless status.success?
  report = JSON.parse(out)
  raise report.inspect unless report.fetch('issues').empty? && report.fetch('skipped').empty?
  findings = report.fetch('findings').map { |f| f.values_at('line', 'kind', 'inputs') }.sort
  raise findings.inspect unless findings == [[3, 'out-of-range-index', [1, 1]], [7, 'packed-boolean', []],
                                             [8, 'out-of-range-index', [2, 2]], [14, 'zero-divisor', [8, 0]]]

  sandbox = Module.new
  sandbox.module_eval(source, file)
  raise unless sandbox::Box::Payload == Array && sandbox::Box::Missing.nil?
  packet = sandbox::Packet.new
  def packet.collect(*args) = args + [:tail]
  raise unless packet.update(id: 7) == [[true, 7], 7, 7, nil]
  raise unless packet.update({}) == [[true, nil], nil, nil, nil]
  raise unless packet.arguments([4, 5]) == [:tail, 2, 5]
  begin
    packet.steps
    raise 'expected zero divisor after two ordered writes'
  rescue ZeroDivisionError => e
    raise unless e.backtrace_locations.first.lineno == 14
  end
end
