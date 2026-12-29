# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'
require 'uri'

hgb = File.expand_path(ARGV.fetch(0))
Dir.mktmpdir('hgb-sarif') do |dir|
  audit = lambda do |path, format, code|
    out, err, status = Open3.capture3(hgb, 'audit', path, format, chdir: dir)
    raise "#{path} #{format}: #{status} #{err}" unless status.exitstatus == code
    JSON.parse(out)
  end

  Dir.mkdir(File.join(dir, 'lib'))
  path = 'lib/a #?%2F"é.rb'
  File.write(File.join(dir, path), "puts \"é𐐀\"; puts 3 if true\n")
  absolute = File.join(dir, path)
  single = audit.call(absolute, '--sarif', 0)
  uri = single.dig('runs', 0, 'results', 0, 'locations', 0, 'physicalLocation', 'artifactLocation', 'uri')
  raise uri.inspect unless uri.start_with?('file:///') && URI::DEFAULT_PARSER.unescape(uri.delete_prefix('file://')) == absolute

  File.write(File.join(dir, 'lib/bad.rb'), "puts )\n")
  File.write(File.join(dir, 'lib/clean.rb'), "puts 1\n")
  json = audit.call('lib', '--json', 1)
  log = audit.call('lib', '--sarif', 1)
  run = log.fetch('runs').fetch(0)
  raise log.inspect unless log['version'] == '2.1.0' && run['columnKind'] == 'unicodeCodePoints'
  raise run.inspect unless run.dig('invocations', 0, 'executionSuccessful')
  raise run.inspect unless run['properties'] == json.slice(*%w[files checked rejected skipped decisions excluded])
  raise json.inspect unless json['checked'] == 2 && json['rejected'] == 1 && json['excluded'].positive?

  rules = run.dig('tool', 'driver', 'rules').to_h { |rule| [rule.fetch('id'), rule.dig('defaultConfiguration', 'level')] }
  raise rules.inspect unless rules == { 'hgb/aot-rejected' => 'error', 'hgb/audit-incomplete' => 'warning',
                                       'hgb/impossible-outcome' => 'note' }
  results = run.fetch('results').dup
  json.fetch('results').each do |file|
    name = file.fetch('file')
    source = File.readlines(File.join(dir, name), encoding: 'UTF-8')
    check = lambda do |item, rule|
      result = results.shift
      raise result.inspect unless result.fetch('ruleId') == rule && result['level'] == rules.fetch(rule)
      raise result.inspect unless result.dig('message', 'text').include?(item.fetch('detail'))
      loc = result.dig('locations', 0, 'physicalLocation')
      uri = loc.dig('artifactLocation', 'uri')
      raise uri unless URI::DEFAULT_PARSER.unescape(uri) == name && !uri.match?(/[^\w.\/%~-]/)
      line = item.fetch('line')
      raise loc.inspect unless loc.dig('region', 'startLine') == line
      prefix = source.fetch(line - 1, '').byteslice(0, item.fetch('column') - 1)
      raise loc.inspect unless loc.dig('region', 'startColumn') == prefix.length + 1
      raise 'fixture must exercise a multibyte column' if name == path && prefix.bytesize == prefix.length
    end
    check.call(file, 'hgb/aot-rejected') if file['status'] == 'rejected'
    file.fetch('findings').each { |finding| check.call(finding, 'hgb/impossible-outcome') }
  end
  raise results.inspect unless results.empty?
  puts 'SARIF audit checks passed'
end
