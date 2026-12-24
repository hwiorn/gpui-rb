# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeSemanticsPlatformTest < Minitest::Test
  A = GPUI::Accessibility

  # allium:GPUI/AccessibleControls
  def test_nested_accesskit_nodes_and_disabled_routes
    original = GPUI.method(:native_run)
    nodes = {}
    GPUI.define_singleton_method(:native_run) do |frames|
      nodes.replace(JSON.parse(test_accessible_tree(frames)).fetch("nodes"))
    end
    GPUI.run do |ui|
      groups = %w[Left Right].map do |label|
        level = A.node(:slider, id: "level", label: "#{label} volume", actions: { increment: -> {} })
        A.node(:group, id: label, label:, disabled: label == "Right", children: [level])
      end
      ui.accessible(A.node(:group, label: "Stereo", children: groups)) { |box| box.text("Output") }
      ui.accessible(A.node(:button, label: "Locked", disabled: true, actions: { click: -> {} })) { |box| box.text("Read only") }
    end
    by_label = nodes.values.to_h { |n| [n.dig("aria", "label"), n] }
    top = by_label.fetch("Stereo").fetch("children").map { |id| nodes.fetch(id) }
    %w[Left Right].each do |name|
      group = by_label.fetch(name)
      assert_includes top, group
      leaf = by_label.fetch("#{name} volume")
      refute_includes top, leaf
      assert_equal [leaf], group.fetch("children").map { |id| nodes.fetch(id) }
      assert_equal(name == "Left" ? ["Increment"] : [], leaf.fetch("aria").fetch("on_action", []))
    end
    assert_empty by_label.fetch("Locked").fetch("aria").fetch("on_action", [])
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
