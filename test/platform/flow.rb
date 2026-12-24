# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class PlatformFlowTest < Minitest::Test
  def drive(keys, click: nil, &block)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) do |frames|
      click ? test_click_keys(frames, *click, keys) : test_keys(frames, keys)
    end
    GPUI.run(&block)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/FocusOwnership allium:GPUI/Slider
  def test_enabling_earlier_slider_keeps_its_sibling_focused
    first, second = GPUI.state(0), GPUI.state(0)
    drive(%w[tab right right]) do |ui|
      ui.slider("First", first, min: 0, max: 10, disabled: second.value.zero?)
      ui.slider("Second", second, min: 0, max: 10)
    end
    assert_equal [0, 2], [first.value, second.value]
  end

  def test_disabling_current_slider_does_not_focus_another
    first, second = GPUI.state(0), GPUI.state(0)
    drive(%w[tab right right]) do |ui|
      ui.slider("First", first, min: 0, max: 10, disabled: first.value.positive?)
      ui.slider("Second", second, min: 0, max: 10)
    end
    assert_equal [1, 0], [first.value, second.value]
  end

  def test_multiple_sliders_can_share_a_value
    level = GPUI.state(0)
    changed = []
    drive(%w[tab right right shift-tab right]) do |ui|
      ui.slider("A", level, min: 0, max: 10, disabled: level.value.zero?, focus_key: :a) { changed << :a }
      ui.slider("B", level, min: 0, max: 10, focus_key: :b) { changed << :b }
    end
    assert_equal %i[b b a], changed
  end

  # allium:GPUI/FocusOwnership allium:GPUI/SurfaceKeys
  def test_enabling_key_handlers_does_not_steal_key_up
    enabled = GPUI.state(false)
    events = []
    collect = ->(event) { events << [event.kind, event.key]; enabled.value = true }
    drive(%w[tab a b]) do |ui|
      other = enabled.value ? ->(_) { events << :wrong } : nil
      ui.interactive(on_press: ->(_) {}, on_key_down: other, on_key_up: other) { |box| box.text("First") }
      ui.interactive(on_key_down: collect, on_key_up: collect) { |box| box.text("Second") }
    end
    assert_equal [[:key_down, "a"], [:key_up, "a"], [:key_down, "b"], [:key_up, "b"]], events
  end

  def test_explicit_surface_keys_follow_reordered_controls
    flipped = GPUI.state(false)
    events = []
    drive(%w[tab a b]) do |ui|
      (flipped.value ? %w[B A] : %w[A B]).each do |name|
        key = ->(e) { events << [name, e.key]; flipped.value = true }
        ui.interactive(focus_key: name, on_key_down: key) { |box| box.text(name) }
      end
    end
    assert_equal [["A", "a"], ["A", "b"]], events
  end

  def test_picker_keeps_keyboard_focus_after_commit_replaces_the_cursor
    chosen = GPUI.state("A")
    picker = GPUI::Picker.new(%w[A B C], selected: chosen)
    hits = []
    drive(%w[tab tab down enter down enter]) do |ui|
      ui.picker("City", picker, height: 90) { |name| hits << name }
    end
    assert_equal %w[B C], hits
  end

  # allium:GPUI/Slider allium:GPUI/SurfaceKeys
  def test_skip_disabled_slider_and_keep_focus_across_updates
    muted, level = GPUI.state(10), GPUI.state(0)
    changes = []
    drive(%w[tab right right right right left home end ctrl-left]) do |ui|
      ui.slider("Muted", muted, min: 0, max: 10, disabled: true) { flunk }
      ui.slider("Level", level, min: 0, max: 10, step: 4) { |n| changes << n }
    end
    assert_equal 10, muted.value
    assert_equal 10, level.value
    assert_equal [4, 8, 10, 8, 0, 10], changes
  end

  # allium:GPUI/Picker allium:GPUI/TableKeys
  def test_filter_and_highlight_before_explicit_commit
    chosen = GPUI.state("Alpha")
    picker = GPUI::Picker.new(%w[Alpha Berlin Boston Bergen], selected: chosen)
    picker.query.value = "BE"
    calls = []
    drive(%w[tab tab down enter up]) do |ui|
      ui.picker("City", picker, height: 72) { |item| calls << item }
    end
    assert_equal ["Bergen"], calls
    assert_equal "Bergen", chosen.value
    assert_equal "BE", picker.query.value
  end

  def test_slider_failure_preserves_original_exception
    level = GPUI.state(0)
    problem = IOError.new("apply setting")
    error = assert_raises(IOError) do
      drive(%w[tab right right]) do |ui|
        ui.slider("Level", level, min: 0, max: 10) { raise problem }
      end
    end
    assert_same problem, error
    assert_equal 1, level.value
  end

  def test_clicking_a_keyboard_surface_moves_focus_before_typing
    keys = []
    drive(%w[right shift-tab left], click: [126, 16]) do |ui|
      ui.row do |row|
        2.times do |i|
          row.interactive(on_key_down: ->(event) { keys << [i, event.key] }) do |area|
            area.canvas(width: 96, height: 40) do |pen|
              pen.text(2, 3, "한글 #{i}", color: "#265fa8")
              pen.text(84, 30, "Clipped", color: "#202124")
            end
          end
        end
      end
    end
    assert_equal [[1, "right"], [0, "left"]], keys
  end

  def test_table_click_activates_and_following_arrow_only_navigates
    chosen = []
    selected = GPUI.state(2)
    rows = GPUI::TableModel.new(["City"], count: 4) { |i| ["City #{i}"] }
    drive(%w[down], click: [40, 38]) do |ui|
      ui.virtual_table(rows, height: 110, selected:) { |i| chosen << i }
    end
    assert_equal [0], chosen
    assert_equal 1, selected.value
  end

  def test_pointer_then_key_in_one_slider
    value = GPUI.state(0)
    values = []
    drive(%w[right], click: [56, 32]) do |ui|
      ui.slider("Volume", value, min: 0, max: 10, width: 112) { |n| values << n }
    end
    assert_equal [5, 6], values
    assert_equal 6, value.value
  end
end
