# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeAccessibleRequestsPlatformTest < Minitest::Test
  A = GPUI::Accessibility

  def drive(kind, action, &handler)
    original = GPUI.method(:native_run)
    tree = {}
    GPUI.define_singleton_method(:native_run) do |frames|
      token = JSON.parse(frames.first).dig("children", 0, "a11y", "children", 0, "actions", action.to_s)
      tree.replace(JSON.parse(test_accessibility_request(frames, token, kind)))
    end
    GPUI.run do |ui|
      item = A.node(:slider, id: "level", label: "Master", requests: { action => handler })
      group = A.node(:group, id: "channel", active_child: "level", children: [item])
      ui.accessible(group) { |box| box.text("Mix") }
    end
    tree.fetch("nodes").values.find { |node| node.dig("aria", "label") == "Master" }.fetch("aria")
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/ScopeAccess
  def test_accesskit_payloads_through_production_listener
    received = []
    [["focus", :focus, "Focus"], ["numeric", :set_value, "SetValue"], ["page", :scroll_down, "ScrollDown"]].each do |kind, action, name|
      aria = drive(kind, action) { |request| received << [request.action, request.kind, request.data, request.target_id] }
      assert_includes aria.fetch("on_action"), name
    end
    assert_equal [[:focus, :none, nil, "level"], [:set_value, :numeric_value, 7.25, "level"],
                  [:scroll_down, :scroll_unit, "page", "level"]], received
  end

  # allium:GPUI/ScopeAccess
  def test_request_failure_keeps_original_exception
    original = ArgumentError.new("volume rejected")
    caught = assert_raises(ArgumentError) { drive("numeric", :set_value) { |_| raise original } }
    assert_same original, caught
  end

  # allium:GPUI/ScopeAccess
  def test_remaining_accesskit_action_variants
    [
      ["custom", :custom_action, :custom_action, -7],
      ["text", :replace_selected_text, :value, "한字"],
      ["hint", :scroll_into_view, :scroll_hint, "bottom_edge"],
      ["point", :scroll_to_point, :scroll_to_point, [12.5, -3.0]],
      ["offset", :set_scroll_offset, :set_scroll_offset, [3.5, 7.0]],
      ["selection", :set_text_selection, :set_text_selection, [[4, 2], [6, 8]]]
    ].each do |fixture, action, kind, data|
      seen = []
      drive(fixture, action) { |request| seen << [request.kind, request.data] }
      assert_equal [[kind, data]], seen
    end
  end

  # allium:GPUI/ScopeAccess
  def test_flat_parent_validation_and_deep_accesskit_tree
    original = GPUI.method(:native_run)
    item = A.node(:label, id: "end", label: "End")
    group = 128.times.reduce(item) { |child, index| A.node(:group, id: "g#{index}", children: [child]) }
    tree = {}
    GPUI.define_singleton_method(:native_run) do |frames|
      tree.replace(JSON.parse(test_accessible_tree(frames)))
    end
    GPUI.run { |ui| ui.accessible(group) { |box| box.text("Tree") } }
    nodes = tree.fetch("nodes")
    assert nodes.values.any? { |row| row.dig("aria", "label") == "End" }
    frame = JSON.parse(GPUI::Session.new { |ui| ui.accessible(group) { |box| box.text("Tree") } }.snapshot)
    GPUI.send(:native_validate, JSON.generate(frame))
    [{ "parent" => 2 }, { "parent" => 0, "id" => "g126" }, { "parent" => nil },
     { "children" => [{ "role" => "group", "id" => "nested" }] }].each do |bad|
      changed = JSON.parse(JSON.generate(frame))
      changed.dig("children", 0, "a11y", "children", 1).merge!(bad)
      assert_raises(ArgumentError, bad.inspect) { GPUI.send(:native_validate, JSON.generate(changed)) }
    end
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
