# frozen_string_literal: true

require "gpui/testing"

abort "expected production schema validator" unless GPUI.respond_to?(:native_validate, true) && !defined?(GPUI::TEST_PLATFORM)
paths = Dir[File.join(__dir__, "../examples/native_*.rb")].sort
abort "expected 13 native examples" unless paths.length == 13
paths.each do |path|
  driver = GPUI::Testing::Driver.load(path)
  GPUI.send(:native_validate, driver.snapshot)
  driver.refresh
  GPUI.send(:native_validate, driver.snapshot)
ensure
  driver&.close
end
marks = GPUI::Testing::Driver.load(File.join(__dir__, "../examples/marks.rb"))
web = GPUI::Testing::Driver.load(File.join(__dir__, "../examples/web.rb"))
[marks, web, *GPUI::Testing::Driver.load_windows(File.join(__dir__, "../examples/services.rb"))].each do |driver|
  GPUI.send(:native_validate, driver.snapshot)
ensure
  driver.close
end
abort "decoder registry mismatch" unless GPUI::Image.extensions == GPUI.native_image_extensions
puts "Validated #{paths.length} native demos twice against the production extension"
