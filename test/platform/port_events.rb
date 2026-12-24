# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class PortEventPlatformTest < Minitest::Test
  def drive(method, *args, &block)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| send(method, frames, *args) }
    GPUI.run(&block)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_resize_and_hide_wire_commands_validate_without_using_the_os
    GPUI.send(:native_validate_commands, [JSON.generate(kind: :resize, width: 700, height: 480),
                                          JSON.generate(kind: :hide_application)])
    assert_raises(ArgumentError) do
      GPUI.send(:native_validate_commands, [JSON.generate(kind: :resize, width: 0, height: 480)])
    end
  end

  def test_resize_changes_the_logical_bounds_in_the_memory_platform
    original = GPUI.method(:native_run)
    dimensions = nil
    GPUI.define_singleton_method(:native_run) { |frames| dimensions = test_resize_bounds(frames) }
    GPUI.run(on_open: -> { GPUI.desktop.resize(734, 468) }) { |ui| ui.text("Resize") }
    assert_equal [734, 468], dimensions
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_outside_click_does_not_activate_replacement
    seen = []
    shown = GPUI.state(true)
    drive(:test_click_keys, 20, 18, []) do |ui|
      title = shown.value ? "Open" : "Delete"
      ui.button(title, style: GPUI.style(width: 100, height: 50)) { seen << title }
      if shown.value
        dismiss = -> { seen << :outside; shown.value = false }
        ui.anchored(x: 250, y: 120, on_mouse_down_out: dismiss) { |box| box.button("Popup") {} }
      end
    end
    assert_equal [:outside], seen
  end

  def test_hover_can_leave_a_button_after_repaint
    seen = []
    drive(:test_port_motion) do |ui|
      ui.button("Hover", style: GPUI.style(width: 180, height: 72), on_hover: ->(inside) { seen << inside }) {}
    end
    assert_equal [true, false], seen
  end

  def test_captured_release_routes_to_the_press_owner_after_redraw
    seen = []
    active = GPUI.state(false)
    drive(:test_release_out) do |ui|
      ui.row do |row|
        [:left, :right].each do |key|
          release = if active.value
                      ->(e) { seen << [key, e.kind, e.button, e.x > 100] }
                    else
                      ->(_) { seen << :stale }
                    end
          row.interactive(focus_key: key, style: GPUI.style(width: 100, height: 60),
                          on_press: ->(e) { active.value = true; seen << [key, e.kind] },
                          on_release: ->(e) { seen << [key, e.kind] if e.button == :left },
                          on_release_out: release) do |box|
            box.text(key.to_s)
          end
        end
      end
    end
    assert_equal [[:left, :press], [:left, :release_out, :left, true]], seen
  end

  def test_pressure_reaches_only_the_hovered_surface
    seen = []
    drive(:test_port_motion) do |ui|
      ui.interactive(style: GPUI.style(width: 180, height: 72),
                     on_pressure: ->(e) { seen << [e.pressure, e.stage] }) do |box|
        box.canvas(width: 180, height: 72) {}
      end
    end
    assert_equal [[0.75, 2]], seen
  end

  def test_tab_index_and_skipped_control
    seen = []
    drive(:test_keys, %w[tab enter tab space shift-tab enter]) do |ui|
      ui.button("Last", tab_index: 3) { seen << :last }
      ui.button("Skip", tab_index: 2, tab_stop: false) { seen << :skip }
      ui.button("First", tab_index: 1) { seen << :first }
    end
    assert_equal %i[first last first], seen
  end

  def test_container_focus_survives_a_redraw
    hits = GPUI.state(0)
    drive(:test_keys, %w[tab enter enter]) do |ui|
      ui.container_query(width: 220, height: 100) do |box, _width, _height|
        box.button("Count") { hits.value += 1 }
      end
      ui.text("Count: #{hits.value}")
    end
    assert_equal 2, hits.value
  end

  def test_inline_click_after_non_ascii_text
    seen = []
    drive(:test_click_keys, 76, 21, []) do |ui|
      ui.interactive_text(size: 16) do |line|
        line.span("é ")
        line.link("Choose this long link") { seen << :chosen }
        line.link("Next") { seen << :other }
      end
    end
    assert_equal [:chosen], seen
  end
end
