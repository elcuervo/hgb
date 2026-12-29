# One status code and one elapsed time in whole milliseconds per record.
raise 'usage: latency PATH' if ARGV.length != 1
samples = []
errors = 0
skipped = 0
File.open(ARGV[0], 'r') do |file|
  file.each_line do |line|
    fields = line.strip.split(' ')
    if fields.length != 2
      skipped += 1
      next
    end
    status = fields[0].to_i
    elapsed = fields[1].to_i
    if status < 100 || status > 599 || elapsed < 0 || fields[0] != status.to_s || fields[1] != elapsed.to_s
      skipped += 1
      next
    end
    samples << elapsed
    errors += 1 if status >= 500
  end
end

puts "requests=#{samples.length}"
puts "server_errors=#{errors}"
puts "skipped=#{skipped}"
unless samples.empty?
  samples.sort!
  # Nearest rank, with zero-based indexing.
  puts "p50_ms=#{samples[(samples.length * 50 - 1) / 100]}"
  puts "p95_ms=#{samples[(samples.length * 95 - 1) / 100]}"
end
