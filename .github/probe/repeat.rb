# Temporary: how often does the input test lose keys, and who has the keyboard then?
require "open3"; require "rbconfig"
results = 8.times.map do |index|
  output, status = Open3.capture2e({ "GPUI_GUI_TESTS" => "1", "GPUI_GUI_TRACE" => "1" }, RbConfig.ruby, "-Ilib",
                                   "-r./.github/probe/keyboard.rb", "test/web_view_input.rb")
  puts "== #{index} #{status.success? ? "ok" : "FAILED"}"
  puts output.lines.grep(/KEYBOARD/).first(status.success? ? 4 : 14), output.lines.grep(/instead of|^keys:|^pasted:|Error/)
  $stdout.flush
  status.success?
end
puts "passed #{results.count(true)} of #{results.size}"
