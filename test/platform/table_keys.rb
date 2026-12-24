# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class TableKeysTest < Minitest::Test
  def drive(keys, &block)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, keys) }
    GPUI.run(&block)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/FocusOwnership allium:GPUI/TableKeys
  def test_inserting_a_table_preserves_the_active_owner
    first, second = GPUI.state(0), GPUI.state(0)
    model = GPUI::TableModel.new(["Name"], count: 5) { |i| [i.to_s] }
    activated = []
    drive(%w[tab down down enter]) do |ui|
      if second.value.positive?
        ui.virtual_table(model, selected: first, height: 70) { |i| activated << [:first, i] }
      end
      ui.virtual_table(model, selected: second, height: 70) { |i| activated << [:second, i] }
    end
    assert_equal [0, 2], [first.value, second.value]
    assert_equal [[:second, 2]], activated
  end

  def test_table_keys_distinguish_two_views_of_one_selection
    selected = GPUI.state(0)
    model = GPUI::TableModel.new(["Name"], count: 5) { |i| [i.to_s] }
    activated = []
    drive(%w[tab down enter shift-tab enter]) do |ui|
      if selected.value.positive?
        ui.virtual_table(model, selected:, height: 70, focus_key: 1) { activated << :first }
      end
      ui.virtual_table(model, selected:, height: 70, focus_key: 2) { activated << :second }
    end
    assert_equal %i[second first], activated
  end

  def test_lazy_navigation_and_explicit_activation
    selected = GPUI.state(0)
    activated = []
    reads = []
    model = GPUI::TableModel.new(["ID"], count: 100_000) { |i| reads << i; [i.to_s] }
    drive(%w[tab up down pagedown ctrl-down enter end down space pageup enter home enter]) do |ui|
      ui.virtual_table(model, height: 96, selected: selected) { |i| activated << i }
    end
    assert_equal [5, 99_999, 99_995, 0], activated
    assert_equal 0, selected.value
    assert_includes reads, 99_999
    assert_operator reads.size, :<, 500
  end

  def test_independent_focus_and_read_only_skip
    first = GPUI.state(1)
    last = GPUI.state(2)
    model = GPUI::TableModel.new(["ID"], count: 20) { |i| [i.to_s] }
    drive(%w[tab down tab down shift-tab down]) do |ui|
      ui.virtual_table(model, height: 96, selected: first, widths: [96], alignments: [:right])
      ui.virtual_table(model, height: 96)
      ui.virtual_table(model, height: 96, selected: last)
    end
    assert_equal [3, 3], [first.value, last.value]
  end
end
