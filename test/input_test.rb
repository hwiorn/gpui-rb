require "minitest/autorun"
require "gpui"

class InputTest < Minitest::Test
  def test_input_has_a_foreground_background_pair_independent_of_parent
    %i[plain dark retro].each do |theme|
      [false, true].each do |multiline|
        session = GPUI::Session.new(theme:) { |ui| ui.input(GPUI.state("abc"), multiline:) }
        style = JSON.parse(session.snapshot).dig("children", 0, "style")
        assert_equal({"color" => 0x202124, "background" => 0xffffff}, style)
      end
    end
    style = GPUI.style(color: "#dddddd", background: "#17191c")
    field = GPUI.build { |ui| ui.input(GPUI.state("custom"), style:) }.children.first
    assert_equal style, field.style
    assert_raises(TypeError) { GPUI.build { |ui| ui.input(GPUI.state(""), style: false) } }
  end

  def test_editing
    state = GPUI.state("한")
    session = GPUI::Session.new do |ui|
      ui.input(state, placeholder: "이름")
      ui.text(state.value)
    end
    initial = JSON.parse(session.snapshot).fetch("children").first
    assert_equal "이름", initial.fetch("placeholder")
    assert_equal "한", initial.fetch("content")
    result = JSON.parse(session.edit(initial.fetch("id"), "한글🌐"))
    assert_equal "한글🌐", state.value
    assert_equal state.value, result.dig("children", 1, "content")
    assert_raises(IndexError) { session.edit(-1, "x") }
    assert_raises(TypeError) { session.edit(initial.fetch("id"), 5) }
    assert_equal "한글🌐", state.value
  end

  def test_invalid
    assert_raises(TypeError) { GPUI.build { |ui| ui.input(GPUI.state(2)) } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.input("x") } }
  end
end
