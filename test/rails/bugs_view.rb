# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-bug-view') do |root|
  current = File.join(root, 'current')
  before = File.join(root, 'before')
  # The slash in a closing script tag can occur across a directory boundary.
  directory = 'quote<'
  name = 'sCrIpT><script>bad() & "x".rb'
  [current, before].each do |path|
    Dir.mkdir(path)
    Dir.mkdir(File.join(path, 'app'))
    Dir.mkdir(File.join(path, 'app', directory))
  end
  file = File.join(current, 'app', directory, name)
  report = lambda do |*args|
    cli = [ARGV.fetch(0), 'verify', current, '--bugs', *args]
    json, err, status = Open3.capture3(*cli, '--json')
    raise err if json.empty?
    html, err, result = Open3.capture3(*cli, '--html')
    raise err unless result.exitstatus == status.exitstatus
    raise 'path escaped its data block' if html.include?(name)
    payload = html[%r{<script\b[^>]*type="application/json"[^>]*>(.*?)</script>}mi, 1]
    raise 'missing or unsafe offline report data' unless payload && !payload.include?('<')
    data = JSON.parse(payload)
    raise 'offline report differs from CLI evidence' unless data == JSON.parse(json)
    data
  end

  File.write(file, "def price; 12 / 4; end\n")
  clean = report.call
  raise clean.inspect unless clean.fetch('findings').empty? && clean.fetch('issues').empty?

  File.write(file, "def price; 12 / 0; end\n")
  issue = report.call.fetch('findings').find { |f| f['method'] == 'price' }
  raise issue.inspect unless issue && issue.fetch('file') == File.join(directory, name) && issue.fetch('inputs') == [12, 0]

  File.write(File.join(before, 'app', directory, name), "def old_price; 12 / 0; end\n")
  diff = report.call('--against', before)
  changes = diff.fetch('findings').map { |f| f.values_at('method', 'revision') }
  raise diff.inspect unless changes.include?(%w[price added]) && changes.include?(%w[old_price removed])

  File.write(file, "def price(\n")
  incomplete = report.call
  raise incomplete.inspect unless incomplete.fetch('issues').any? { |line| line.include?(name) }
end
