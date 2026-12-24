require "minitest/autorun"
require "gpui"

class ButtonTest < Minitest::Test
  def test_disabled_control_never_dispatches_and_other_handlers_keep_their_indices
    calls = []
    session = GPUI::Session.new do |ui|
      ui.button("Save", disabled: true, tooltip: "파일 선택") { calls << :save }
      ui.button("Open") { calls << :open }
    end
    first, second = JSON.parse(session.snapshot).fetch("children")
    assert_equal true, first.fetch("disabled")
    assert_equal "파일 선택", first.fetch("tooltip")
    session.update(first.fetch("id"))
    assert_empty calls
    session.update(second.fetch("id"))
    assert_equal [:open], calls
  end

  def test_default_and_direct_click
    hint = +"Action"
    disabled, enabled = GPUI.build do |ui|
      ui.button("Close", tooltip: hint, disabled: true) { flunk }
      ui.button("Open") {}
    end.children
    hint.clear
    assert_predicate disabled.tooltip, :frozen?
    assert_equal "Action", disabled.tooltip
    assert_nil disabled.click
    refute enabled.disabled
    assert_nil enabled.tooltip
  end

  def test_reenabled_button_invokes_exactly_once
    disabled = true
    count = 0
    session = GPUI::Session.new do |ui|
      ui.button("Enable") { disabled = false }
      ui.button("Run", disabled:) { count += 1 }
    end
    session.snapshot
    session.update(1)
    assert_equal 0, count
    patch = JSON.parse(session.update(0)).fetch("patch")
    assert_equal false, patch.dig(0, 1, "disabled")
    session.update(1)
    assert_equal 1, count
  end

  def test_invalid_properties
    GPUI.build do |ui|
      assert_raises(TypeError) { ui.button("Open", disabled: nil) {} }
      assert_raises(TypeError) { ui.button("Open", tooltip: false) {} }
      ["", "  ", "x\0y", "\xff".b].each do |text|
        assert_raises(ArgumentError) { ui.button("Open", tooltip: text) {} }
      end
    end
  end
end
