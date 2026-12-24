# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class ServicesExampleTest < Minitest::Test
  def setup
    @driver = GPUI::Testing::Driver.load_windows(File.expand_path("../examples/services.rb", __dir__)).fetch(0)
  end

  def teardown
    @driver.close
  end

  def shown(text)
    assert @driver.texts.any? { |line| line.include?(text) }, "#{text.inspect} missing from #{@driver.texts.inspect}"
  end

  # allium:GPUI/ServiceExample
  def test_results_of_every_request_are_shown
    @driver.press("Paste picture").reply(:paste_image, nil)
    shown "No picture"
    @driver.press("Paste picture").reply(:paste_image, "\x89PNG\r\n\x1A\nrest".b)
    shown "Pasted a picture"
    assert_includes @driver.snapshot, "\x89PNG\r\n\x1A\nrest".b.unpack1("H*")
    @driver.press("Paste files").reply(:paste_paths, ["/mock/a.txt"])
    shown "/mock/a.txt"
    @driver.press("Store secret").reply(:store_credential, "denied")
    shown "denied"
    @driver.press("Read secret").reply(:read_credential, GPUI::Credential.new(username: "tester", secret: "hunter2"))
    shown "tester"
    refute @driver.texts.any? { |line| line.include?("hunter2") }
    @driver.press("Delete secret").reply(:delete_credential, nil)
    shown "Deleted"
    @driver.press("Stay awake").reply(:prevent_sleep, true)
    shown "Staying awake"
    @driver.press("System status").reply(:system_status, GPUI::SystemStatus.new(power_mode: :low_power, thermal_state: :fair))
    shown "low_power"
    @driver.press("Register links").reply(:register_url_scheme, "not installed")
    shown "not installed"
    @driver.press("Environment").reply(:environment, GPUI::Environment.new(keyboard_layout: "id", keyboard_name: "ABC", text_scale: 1.0, reduce_motion: false))
    shown "ABC"
    shown "reduced motion false"
    @driver.press("Read search text").reply(:search_text, "from elsewhere")
    shown "from elsewhere"
    @driver.press("Paste selection").reply(:paste_selection, nil)
    shown "No selection"
    @driver.press("Displays").reply(:displays, [])
    shown "0 displays"
    @driver.press("Window info").reply(:window_info, GPUI::WindowInfo.new(x: 1, y: 2, width: 3, height: 4, scale_factor: 2.0, display: 0,
                                                                          active: true, fullscreen: false, maximized: false, appearance: :dark))
    shown "3x4 at 1,2"
    @driver.press("Store if absent").reply(:store_credential, "a credential already exists")
    shown "already exists"
    @driver.press("Input state").reply(:input_state, GPUI::InputState.new(x: 5, y: 6, shift: true, alt: false, control: false, platform: false,
                                                                          capslock: false, keyboard: false, hovered: true, dragging: false, pending_keys: []))
    shown "Pointer 5,6, shift true"
    @driver.press("Platform").reply(:platform, GPUI::PlatformInfo.new(os: "linux", compositor: "Wayland", auto_hide_scrollbars: false, mixed_paths: false,
                                                                      text_rendering: :subpixel, window_controls: [], buttons: nil, gpu: nil))
    shown "linux Wayland, text subpixel"
    @driver.press("Tab titles").reply(:tabs, %w[One Two])
    shown "Tabs: One, Two"
    assert_empty @driver.pending_requests
  end

  # allium:GPUI/ServiceExample
  def test_keys_are_shown_only_on_request
    @driver.keystroke("k", platform: true)
    refute @driver.texts.any? { |line| line.include?("Key k") }
    @driver.press("Watch keys")
    @driver.keystroke("k", platform: true)
    shown "Key k"
  end

  # allium:GPUI/ServiceExample
  def test_a_key_is_consumed_only_on_request
    refute @driver.intercept("x")
    @driver.press("Block x")
    assert @driver.intercept("x")
    refute @driver.intercept("y")
    shown "Consumed x"
  end

  # allium:GPUI/ServiceExample
  def test_events_are_shown
    @driver.visible(false).missing_text(["\u{10FFFF}"])
    shown "Window covered"
    shown "U+10FFFF"
    @driver.open_urls(["gpui-services://hello"])
    shown "gpui-services://hello"
    %i[sleep wake thermal displays keyboard_layout text_scale quit].each { |event| @driver.system_event(event); shown event.to_s }
    @driver.appearance(:dark)
    shown "dark"
    @driver.activate(true)
    shown "active"
    @driver.command(:note)
    shown "Dock command"
  end

  # allium:GPUI/ServiceExample
  def test_unsaved_changes_hold_the_window
    @driver.press("Mark unsaved")
    refute @driver.request_close
    @driver.reply(:prompt, 0)
    refute_predicate @driver, :closed?
    @driver.press("Mark saved")
    assert @driver.request_close
  end

  # allium:GPUI/ServiceExample
  def test_commands_without_a_reply_are_accepted
    ["Copy picture", "Allow sleep", "Copy link command", "Dark", "Light", "Follow system", "Preview this file", "Symbols",
     "Merge tabs", "Split tab", "Tab overview", "Bell", "Share search text", "Copy selection", "Attention in 3 s",
     "Reduce motion", "Allow motion", "Hide pointer while typing", "Keep pointer", "Hide dock icon", "Show dock icon",
     "Borderless fullscreen", "Titlebar double click", "Hide titlebar", "Show titlebar", "Move traffic lights",
     "Blurred background", "Opaque background", "Grayscale text", "Default text", "Resize from corner", "Window menu"].each { |name| @driver.press(name) }
    assert_empty @driver.pending_requests
  end
end
