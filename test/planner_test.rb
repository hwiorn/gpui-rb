require "minitest/autorun"
require "gpui"

class PlannerTest < Minitest::Test
  def setup
    # Intercept the entry point without touching the real GPUI singleton.
    app = Module.new
    api = Module.new
    api.define_singleton_method(:const_missing) { |name| GPUI.const_get(name) }
    api.define_singleton_method(:method_missing) { |name, *args, **opts, &block| GPUI.public_send(name, *args, **opts, &block) }
    api.define_singleton_method(:run) { |**_, &block| app.const_set(:Render, block) }
    app.const_set(:GPUI, api)
    path = File.expand_path("../examples/planner.rb", __dir__)
    app.module_eval(File.read(path), path)
    @render = app.const_get(:Render)
  end

  def nodes(node = GPUI.build(&@render))
    node.is_a?(GPUI::Layout) ? node.children.flat_map { |child| nodes(child) } : [node]
  end

  def button(label)
    nodes.grep(GPUI::Button).find { |item| item.label == label } || flunk("Missing #{label}")
  end

  def click(label)
    button(label).click
  end

  def test_create_edit_complete_filter_delete
    click("New task")
    assert button("Save").disabled
    nodes.grep(GPUI::Input).first.state.value = "  Call Hana  "
    save = button("Save")
    save.click
    save.click
    assert_equal 1, nodes.grep(GPUI::Button).count { |b| b.label == "Call Hana" }
    click("Call Hana")
    nodes.grep(GPUI::Input).first.state.value = "Call Mina"
    click("Save")
    click("Call Mina")
    click("Mark done")
    click("Done")
    click("Call Mina")
    click("Back")
    click("Call Mina")
    click("Delete")
    refute nodes.grep(GPUI::Button).any? { |b| b.label == "Call Mina" }
  end

  def test_back_discards_edits_and_empty_filter
    click("New task")
    nodes.grep(GPUI::Input).first.state.value = "discard"
    click("Back")
    click("New task")
    assert_empty nodes.grep(GPUI::Input).first.state.value
    click("Back")
    click("Done")
    10.times do
      break if nodes.grep(GPUI::Text).any? { |n| n.content == "Nothing here yet" }
      click("Reopen")
    end
    assert nodes.grep(GPUI::Text).any? { |n| n.content == "Nothing here yet" }
  end

  def test_long_title_is_truncated_only_in_list
    title = "기획을 위한 자료와 이미지 정리" * 2
    click("New task")
    nodes.grep(GPUI::Input).first.state.value = title
    click("Save")
    assert button(title).style.truncate
    assert_equal title, button(title).tooltip
    click(title)
    field = nodes.grep(GPUI::Input).first
    assert_equal title, field.state.value
    assert field.wrap
    assert_equal :center, button("Save").style.text_align
    field.state.value = "새 제목"
    click("Save")
    assert button("새 제목")
  end
end
