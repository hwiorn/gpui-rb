# Temporary: repeat.rb TEST TIMES BUSY. Are failures slow or stuck? Every line gets its time.
require "rbconfig"; require "etc"
test, times, busy = ARGV[0], ARGV[1].to_i, ARGV[2].to_i
source = File.read(test).sub("Timeout.timeout(60)", "Timeout.timeout(110)")
copy = File.join(File.dirname(test), "probe_copy.rb"); File.write(copy, source)
puts "#{Etc.nprocessors} processors, #{busy} busy"
passed = times.times.count do |index|
  # The load ends by itself. What was only slow then finishes, and what is stuck does not.
  load = Array.new(busy) { spawn(RbConfig.ruby, "-e", "t = Process.clock_gettime(Process::CLOCK_MONOTONIC); loop { break if Process.clock_gettime(Process::CLOCK_MONOTONIC) - t > 50 }") }
  start = Process.clock_gettime(Process::CLOCK_MONOTONIC); lines = []
  pipe = IO.popen([{ "GPUI_GUI_TESTS" => "1", "GPUI_GUI_TRACE" => "1" }, RbConfig.ruby, "-Ilib", copy, err: [:child, :out]])
  pipe.each_line { |line| lines << format("%6.2f %s", Process.clock_gettime(Process::CLOCK_MONOTONIC) - start, line) }
  pipe.close
  load.each { |pid| Process.wait(pid) }
  ok = $?.success?
  puts "== #{index} #{ok ? "ok" : "FAILED"} #{lines.last}"
  puts lines.last(45) unless ok
  $stdout.flush
  ok
end
puts "passed #{passed} of #{times}"
