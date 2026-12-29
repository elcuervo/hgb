# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

hgb = File.expand_path(ARGV.fetch(0))
Dir.mktmpdir('hgb audit') do |root|
  run = lambda do |code, *args|
    out, err, status = Open3.capture3(hgb, 'audit', *args, chdir: root)
    raise "#{args}: #{status} #{err} #{out}" unless status.exitstatus == code
    args.last == '--json' ? JSON.parse(out) : out
  end
  Dir.chdir(root) do
    Dir.mkdir('app')
    Dir.mkdir('app/lib')
    File.write('app/ignored.txt', 'puts )')
    empty = run.call(2, 'app', '--json')
    raise empty.inspect unless empty['files'].zero? && empty['results'].empty?
    File.write('app/lib/ok.rb', "puts 42 if true\n")
    File.write('app/check.rb', "raise 'never execute me'\n")
    complete = run.call(0, 'app', '--json')
    raise complete.inspect unless complete.values_at('version', 'files', 'checked', 'rejected', 'skipped', 'decisions', 'excluded') == [1, 2, 2, 0, 0, 1, 1]
    raise complete.inspect unless complete['results'].map { |r| r['file'] } == %w[app/check.rb app/lib/ok.rb]
    raise complete.inspect unless complete['results'].last['findings'].first['detail'].include?('excluded')
    raise 'missing single-file finding' unless run.call(0, 'app/lib/ok.rb').include?('1 of 2 outcomes excluded')
    File.write('app/bad.rb', 'puts )')
    rejected = run.call(1, 'app', '--json')
    raise rejected.inspect unless rejected['rejected'] == 1 && rejected.dig('results', 0, 'line') == 1
    File.binwrite('app/bytes.rb', "\xff")
    File.symlink('lib/ok.rb', 'app/link.rb')
    File.symlink('..', 'app/lib/cycle')
    File.open('app/oversize.rb', 'w') { |f| f.truncate(8 * 1024 * 1024 + 1) }
    partial = run.call(2, 'app', '--json')
    raise partial.inspect unless partial.values_at('checked', 'rejected', 'skipped') == [2, 1, 3]
    raise partial.inspect if partial['results'].any? { |r| r['status'] == 'skipped' && r['detail'].empty? }
    raise 'missing directory treated as complete' unless run.call(2, 'absent', '--json')['skipped'] == 1
    run.call(2)
    run.call(2, 'app', '--wrong')
  end
end
puts 'Project audit checks passed'
