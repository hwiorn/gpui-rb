# Temporary: repeat.rb TEST TIMES BUSY. Are failures slow or stuck? Every line gets its time.
require "rbconfig"; require "etc"
test, times, busy = ARGV[0], ARGV[1].to_i, ARGV[2].to_i
source = File.read(test).sub("Timeout.timeout(60)", "Timeout.timeout(110)")
if test.include?("input")
  # What the page really gets around the double click, read at once and again two steps later.
  change = lambda { |from, to| raise from unless source.include?(from); source = source.sub(from) { to } }
  change.call("<script>var log=[];", '<script>var log=[],raw=[];for(const n of ["pointerdown","pointerup","pointercancel","mousedown","mouseup","click","blur","focus"])window.addEventListener(n,e=>raw.push(Math.round(performance.now())+" "+n+" "+(e.target.id||e.target.nodeName||"window")+" "+e.detail+" "+Math.round(e.clientX)+","+Math.round(e.clientY)),true);')
  change.call('web.evaluate("log = []; 1")', 'web.evaluate("log = []; raw.push(Math.round(performance.now())+\' reset\'); 1")')
  change.call('read.call("clicks", "log.join(\' \')");', 'read.call("clicks", "raw.push(Math.round(performance.now())+\' read\'); log.join(\' \')");')
  change.call('read.call("selection",', 'read.call("clicks_later", "log.join(\' \')"); read.call("events", "raw.slice(-45).join(\'; \')"); read.call("selection",')
end
copy = File.join(File.dirname(test), "probe_copy.rb"); File.write(copy, source)
puts "#{Etc.nprocessors} processors, #{busy} busy"
passed = times.times.count do |index|
  # The load ends by itself. What was only slow then finishes, and what is stuck does not.
  load = Array.new(busy) { spawn(RbConfig.ruby, "-e", "t = Process.clock_gettime(Process::CLOCK_MONOTONIC); loop { break if Process.clock_gettime(Process::CLOCK_MONOTONIC) - t > 50 }") }
  start = Process.clock_gettime(Process::CLOCK_MONOTONIC); lines = []
  pipe = IO.popen([{ "GPUI_GUI_TESTS" => "1", "GPUI_GUI_TRACE" => "1" }, RbConfig.ruby, "-Ilib", copy, err: [:child, :out]])
  pipe.each_line { |line| lines << format("%6.2f %s", Process.clock_gettime(Process::CLOCK_MONOTONIC) - start, line) }
  pipe.close
  ok = $?.success?
  load.each { |pid| Process.wait(pid) }
  puts "== #{index} #{ok ? "ok" : "FAILED"} #{lines.last}"
  puts ok ? lines.grep(/"events"/) : lines.last(45)
  $stdout.flush
  ok
end
puts "passed #{passed} of #{times}"
