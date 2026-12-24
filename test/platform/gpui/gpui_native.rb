raise "test platform not installed" unless defined?(GPUI::TEST_PLATFORM) && GPUI::TEST_PLATFORM
raise "incomplete test bridge" unless GPUI.respond_to?(:native_validate, true) && GPUI.respond_to?(:native_run, true)
