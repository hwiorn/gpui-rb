# frozen_string_literal: true

require "gpui/testing"
require "minitest/autorun"
require "open3"

class PortsWindowsTest < Minitest::Test
  def sample(name)
    File.expand_path("../examples/gpui/#{name}.rb", __dir__)
  end

  def driver(name)
    @driver = GPUI::Testing::Driver.load(sample(name))
  end

  def teardown
    @driver&.close
  end

  def frames(name)
    root = File.expand_path("..", __dir__)
    lib = File.dirname($LOADED_FEATURES.find { |file| file.end_with?("/gpui.rb") })
    out, err, status = Open3.capture3(RbConfig.ruby, "-I#{lib}", "-rgpui", File.join(root, "bin/gpui"), "inspect", sample(name))
    assert status.success?, err
    JSON.parse(out)
  end

  def test_layer_shell
    clock = driver(:layer_shell)
    assert clock.texts.any? { |text| text.match?(/\A\d\d:\d\d:\d\d\z/) }
    clock.press("Local time")
    assert clock.text?("Local")
  end

  def test_native_view
    page = driver(:native_view)
    page.command(:palette).press("Count")
    assert page.text?("Clicks: 1")
    page.command(:palette).press("Next page")
    assert page.text?("Page 2")
    page.press("Hide page")
    refute page.text?("Page 2")
  end

  def test_native_view_appkit_field
    fields = driver(:native_view_appkit_field)
    fields.fill("GPUI field", "Ready").press("Apply")
    assert fields.text?("Submitted: Ready")
  end

  def test_on_window_close_quit
    windows = frames(:on_window_close_quit)
    assert_equal 2, windows.size
    windows.each { |frame| assert frame.fetch("shortcuts").key?("cmd-w") }
  end

  def test_window
    @driver = GPUI::Testing::Driver.load_windows(sample(:window)).first
    window = @driver
    window.resize(777, 555)
    assert window.text?("777 × 555")
    window.press("Prompt")
    assert_equal [:prompt], window.pending_requests
    window.reply(:prompt, 0)
    assert window.text?("Confirmed")
  end

  def test_window_movable
    windows = frames(:window_movable)
    assert_equal 4, windows.size
    features = windows.map { |window| window.dig("window", "features") }
    assert_equal [true, false, true, false], features.map { |options| options.fetch("movable") }
    assert_equal %w[standard standard transparent transparent], features.map { |options| options.fetch("titlebar") }
    assert_equal 4, windows.map { |window| window.fetch("window").fetch("title") }.uniq.size
  end

  def test_window_positioning
    windows = frames(:window_positioning)
    assert_equal 9, windows.size
    assert_equal 9, windows.map { |window| window.dig("window", "features", "anchor") }.uniq.size
    assert windows.all? { |window| window.dig("window", "features", "kind") == "popup" }
    assert_equal 9, windows.map { |window| window.fetch("window").fetch("title") }.uniq.size
  end

  def test_window_shadow
    window = driver(:window_shadow)
    window.press("Toggle shadow")
    assert window.text?("Shadow off")
  end
end
