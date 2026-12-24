# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"
require "open3"

class FidelityTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def path(name)
    "#{ROOT}/examples/gpui/#{name}.rb"
  end

  def nodes(frame)
    [frame] + [*frame["children"], frame["child"]].compact.flat_map { |child| nodes(child) }
  end

  # allium:GPUI/PointerOwnership
  def test_drag_finishes_outside_the_control_and_does_not_resume_on_reentry
    app = GPUI::Testing::Driver.load(path("animation"))
    app.pointer(:press, x: 112, y: 10, surface: 1)
    app.pointer(:release_out, x: -10, y: 10, surface: 1, button: :right)
    app.refresh.pointer(:move, x: 224, y: 10, surface: 1, button: :left)
    assert_match(/Drag damping: 32\.0 /, app.texts.join)
    app.pointer(:release_out, x: -10, y: 10, surface: 1)
    app.pointer(:move, x: 0, y: 10, surface: 1, button: :left)
    assert_match(/Drag damping: 32\.0 /, app.texts.join)
  ensure
    app&.close
  end

  # allium:GPUI/MotionEffects
  def test_phase_retargets_native_width_and_color_in_a_repeating_sequence
    target = GPUI.state(0.0)
    session = GPUI::Session.new do |ui|
      ui.opacity_sequence(key: "loading", values: [0.4, 1, 0.4], duration_ms: 1200,
                          repeat: true, easing: :ease_in_out) do |box|
        box.spring_phase(key: "mix", target: target.value, stops: [[16, "#ff0000"], [90, "#112233"]]) {}
      end
    end
    [0.0, 1.0, 0.5].each do |phase|
      target.value = phase
      pulse = JSON.parse(session.snapshot).fetch("children").first
      assert_equal [true, "ease_in_out", 1200], pulse.values_at("repeat", "easing", "duration_ms")
      spring = pulse.dig("child", "children", 0)
      assert_equal ["phase", phase, [[16, 0xff0000], [90, 0x112233]]], spring.values_at("property", "target", "stops")
    end
    target.value = 2.0
    assert_raises(ArgumentError) { session.snapshot }
  ensure
    session&.close
  end

  # allium:GPUI/LocalMedia
  def test_retry_restores_a_single_loading_indicator_and_cache
    app = GPUI::Testing::Driver.load(path("image_loading"))
    app.press("Finish now")
    generations = -> { nodes(JSON.parse(app.snapshot)).filter_map { |node| node["generation"] if node["kind"] == "image_cache" } }
    before = generations.call
    assert_equal 4, before.length
    app.press("Retry Delayed")
    before[1] += 1
    assert_equal before, generations.call
    animations = nodes(JSON.parse(app.snapshot)).select { |node| node["effect"] == "opacity_sequence" }
    assert_equal 1, animations.size
    assert_equal [true, "ease_in_out", 1200], animations.first.values_at("repeat", "easing", "duration_ms")
    assert app.text?("Loading")
    app.press("Finish now")
    refute app.text?("Loading")
  ensure
    app&.close
  end

  # allium:GPUI/WindowControls
  def test_dialog_owner_still_works_after_closing_a_nested_dialog
    windows = GPUI::Testing::Driver.load_windows(path("window"))
    root = windows.first
    root.press("Open dialog")
    parent = windows.last
    parent.press("Open Nested Dialog")
    assert_equal 3, windows.size
    child = windows.last
    refute_same parent, child
    assert_equal "dialog", JSON.parse(child.snapshot).dig("window", "features", "kind")
    child.press("Cancel")
    parent.press("Confirm")
    assert root.refresh.text?("Dialog confirmed")
    root.resize(630, 480).press("Resize")
    assert root.text?("630 × 480")
  ensure
    windows&.each(&:close)
  end

  # allium:GPUI/ExampleIntegration
  def test_installed_inputs_and_cli_inspection_retain_the_native_motion_handlers
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, "#{ROOT}/bin/gpui", "example", "--inspect", "animation")
    assert status.success?, stderr
    tree = nodes(JSON.parse(stdout))
    assert_equal "bounce", tree.find { |node| node["kind"] == "sprite" }.fetch("easing")
    assert tree.any? { |node| node["kind"] == "interactive" && node.fetch("events").include?("release_out") }
    assert tree.any? { |node| node["property"] == "phase" && node.fetch("stops").length == 3 }
    files = Dir.chdir(ROOT) { Gem::Specification.load("gpui.gemspec").files }
    %w[animation painting image image_gallery image_loading window].each do |name|
      assert_includes files, "examples/gpui/#{name}.rb"
    end
    %w[desktop interactive sprite transition window_features testing].each do |name|
      assert_includes files, "sig/#{name}.rbs"
    end
    assert_includes files, "examples/gpui/media/ridge-01.png"
  end
end
