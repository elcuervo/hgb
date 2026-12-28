# frozen_string_literal: true

require 'open3'
require 'tmpdir'

hgb = ARGV.fetch(0)
Dir.mktmpdir('hgb-cache') do |dir|
  # Observe real compiler invocations rather than asserting a latency threshold.
  tool = File.join(dir, 'clang')
  marker = File.join(dir, 'compiled')
  File.write(tool, <<~'SH')
    #!/bin/sh
    : > "$HGB_BUILD_MARKER"
    exec "$HGB_ORIGINAL_CC" "$@"
  SH
  File.chmod(0o755, tool)
  env = { 'XDG_CACHE_HOME' => dir, 'HGB_CACHE' => nil, 'HGB_BUILD_MARKER' => marker,
          'HGB_ORIGINAL_CC' => ENV.fetch('BLOOD_CC', 'clang'), 'BLOOD_CC' => tool, 'BLOOD_RELEASE_CC' => nil }
  source = File.join(dir, 'main.rb')
  exe = File.join(dir, 'native')
  build = lambda do |expected, cached: false|
    File.unlink(marker) if File.exist?(marker)
    out, status = Open3.capture2e(env, hgb, source, '-o', exe)
    raise out unless status.success?
    actual, status = Open3.capture2e(exe)
    raise actual unless status.success? && actual == "#{expected}\n"
    raise "unexpected backend invocation: cached=#{cached}" if File.exist?(marker) == cached
  end

  File.write(source, "puts 17\n")
  build.call(17)
  File.write(exe, 'modified by caller')
  File.chmod(0o600, exe)
  File.write(source, "# unchanged program\nputs 17\n")
  build.call(17, cached: true)
  File.unlink(exe)
  build.call(17, cached: true)

  entry = Dir[File.join(dir, 'hgb', '*')].fetch(0)
  File.open(entry, 'r+b') { |f| f.write('broken') }
  build.call(17)
  File.write(source, "puts 18\n")
  build.call(18)
  File.open(tool, 'a') { |f| f.puts '# new toolchain' }
  build.call(18)
  env['HGB_CACHE'] = '0'
  build.call(18)
  puts 'Native build cache checks passed'
end
