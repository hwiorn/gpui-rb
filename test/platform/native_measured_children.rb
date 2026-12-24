# frozen_string_literal: true
# allium:GPUI/ScopeComposition
require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeMeasuredChildrenPlatformTest < Minitest::Test
  def test_query_scroll_measures_nested_anchor_and_reports_offset
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, %w[tab tab]) }
    handle = GPUI::ScrollHandle.new
    anchor = handle.anchor
    anchor.scroll_to
    reports = []
    GPUI.run do |ui|
      ui.container_query(width: 260, height: 180) do |box|
        box.scroll(height: 90, width: 140, handle:, on_scroll: ->(snapshot) { reports << snapshot }) do |area|
          10.times do |i|
            area.column(style: GPUI.style(height: 30, width: 80)) do |row|
              if i == 5
                row.scroll_anchor(anchor) { |target| target.text("Target") }
              else
                row.text("Item #{i}")
              end
            end
          end
        end
      end
    end
    refute_empty reports
    assert_equal 10, reports.last.children_count
    assert_operator reports.last.offset[1], :<, 0
    assert_nil handle.snapshot
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_native_nested_query_list_and_uniform_deliver_keyboard_activation
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, %w[tab enter]) }
    hits = []
    state = GPUI::ListState.new(count: 1)
    handle = GPUI::UniformListScrollHandle.new
    GPUI.run do |ui|
      ui.container_query(width: 320, height: 180) do |panel|
        panel.list(state:, width: 300, height: 130) do |item, index|
          item.uniform_list(count: 2, row_height: 48, width: 260, height: 96, track_scroll: handle) do |row, inner|
            row.button("Record #{inner}") { hits << [index, inner] }
          end
        end
      end
    end
    assert_equal [[0, 0]], hits
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_native_query_preserves_input_focus_through_edit_and_submit
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, %w[tab ctrl-a backspace enter]) }
    value = GPUI.state("Initial")
    submitted = []
    GPUI.run do |ui|
      ui.container_query(width: 300, height: 160) do |box|
        box.input(value, placeholder: "Name", on_submit: ->(text) { submitted << text })
        box.text("Editing")
      end
    end
    assert_equal "", value.value
    assert_equal [""], submitted
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_native_query_measures_paints_and_targets_canvas
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_pointer(frames) }
    events = []
    paints = []
    GPUI.run do |ui|
      ui.container_query(width: 240, height: 180, fractional: true) do |box, width|
        box.interactive(on_press: ->(event) { events << event }) do |face|
          face.measured_canvas(style: GPUI.style(width: 220, height: 120),
                               prepaint: ->(b) { b.width / 2 }) do |pen, bounds, half|
            paints << [width, half, bounds.height]
            pen.rect(0, 0, half, bounds.height, fill: "#265fa8")
          end
        end
        box.text("Canvas")
      end
    end
    assert_includes paints, [240.0, 110.0, 120.0]
    assert events.any? { |e| e.button == :left && e.x.between?(0, 220) && e.y.between?(0, 120) }
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
