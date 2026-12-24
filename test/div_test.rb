# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

# allium:GPUI/ElementAudit
class DivTest < Minitest::Test
  def test_default_div_is_an_empty_block_with_no_listener
    app = GPUI::Testing::Driver.new { |ui| ui.div }
    node = JSON.parse(app.snapshot).fetch("children").first
    assert_equal "div", node.fetch("kind")
    assert_equal "block", node.fetch("display")
    assert_equal 0, node.fetch("gap")
    assert_empty node.fetch("style")
    assert_empty node.fetch("children")
    assert_nil node["id"]
    assert_nil node["click"]
  ensure
    app&.close
  end

  def test_group_hover_and_tooltip_are_copied_and_encoded
    name = +"palette"
    label = +"Chartreuse"
    style = GPUI.style(background: "#7fff00", hover: "#008000", radius: 5)
    node = GPUI.build do |ui|
      ui.div(display: :row, gap: 6, group: name) do |swatches|
        swatches.div(group_hover: name, style:, tooltip: label)
      end
    end.children.first
    name.clear
    label.clear
    assert_instance_of GPUI::Div, node
    assert_predicate node.children, :frozen?
    assert_predicate node.group, :frozen?
    assert_equal "palette", node.group
    assert_predicate node.children.first.group_hover, :frozen?
    assert_equal "palette", node.children.first.group_hover
    assert_predicate node.children.first.tooltip, :frozen?
    assert_equal "Chartreuse", node.children.first.tooltip

    session = GPUI::Session.new do |ui|
      ui.div(display: :row, gap: 6, group: "palette") do |swatches|
        swatches.div(group_hover: "palette", style:, tooltip: "Chartreuse")
      end
    end
    row = JSON.parse(session.snapshot).fetch("children").first
    assert_equal ["row", 6, "palette"], row.values_at("display", "gap", "group")
    tile = row.fetch("children").first
    assert_equal ["palette", "Chartreuse"], tile.values_at("group_hover", "tooltip")
    assert_equal 0x008000, tile.dig("style", "hover")
    assert_equal 0x7fff00, tile.dig("style", "background")
    assert_kind_of Integer, tile.fetch("id")
    assert_equal '{"patch":[]}', session.update(nil)
  ensure
    session&.close
  end

  def test_plain_div_accepts_live_inputs_and_buttons
    draft = GPUI.state("")
    saved = GPUI.state("")
    app = GPUI::Testing::Driver.new do |ui|
      ui.div(display: :column, gap: 12, tooltip: "Edit") do |form|
        form.input(draft, placeholder: "Name")
        form.div(display: :row) do |row|
          row.button("Save") { saved.value = draft.value }
          row.text("Saved: #{saved.value}")
        end
      end
    end
    assert app.fill("Name", "Grace").press("Save").text?("Saved: Grace")
  ensure
    app&.close
  end

  def test_click_tokens_are_retired_on_replacement_and_removal
    log = []
    handler = -> { log << :first }
    session = GPUI::Session.new do |ui|
      if handler
        ui.div(on_click: handler, style: GPUI.style(hover: "#ff00ff")) do |panel|
          panel.div { |inner| inner.text("Select") }
        end
      end
    end
    first = JSON.parse(session.snapshot).fetch("children").first
    assert_equal 0xff00ff, first.dig("style", "hover")
    session.div_click(first.fetch("click"))
    assert_equal [:first], log
    handler = -> { log << :second }
    second = JSON.parse(session.snapshot).fetch("children").first
    assert_equal first.fetch("id"), second.fetch("id")
    refute_equal first.fetch("click"), second.fetch("click")
    assert_nil session.div_click(first.fetch("click"))
    session.div_click(second.fetch("click"))
    handler = nil
    session.snapshot
    assert_nil session.div_click(second.fetch("click"))
    assert_equal %i[first second], log
  ensure
    session&.close
  end

  def test_invalid_attributes_and_ambiguous_click_targets_are_rejected
    [{ display: :table }, { gap: 1 }, { display: :row, gap: -1 }, { display: :column, gap: 65_536 },
     { group: " " }, { group: "\xFF".b }, { group: "a" * 129 }, { group_hover: "card" },
     { tooltip: "" }, { tooltip: "\0" }, { tooltip: "a" * 4097 }].each do |options|
      assert_raises(ArgumentError, options.inspect) { GPUI.build { |ui| ui.div(**options) } }
    end
    [{ gap: 2.5 }, { group: false }, { group_hover: :card }, { tooltip: [] }, { style: {} },
     { on_click: :go }].each do |options|
      assert_raises(TypeError, options.inspect) { GPUI.build { |ui| ui.div(**options) } }
    end
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.button("Face", appearance: ->(d) { d.div { |inner| inner.button("Go") {} } }) {} }
    end
    assert_raises(ArgumentError) do
      GPUI.build { |ui| ui.button("Face", appearance: ->(d) { d.column { |inner| inner.div(on_click: -> {}) } }) {} }
    end
  end

  def test_hello_world_uses_divs_for_the_original_six_swatches
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/gpui/hello_world.rb", __dir__))
    assert app.text?("Hello, World!")
    panel = JSON.parse(app.snapshot).fetch("children").first
    assert_equal ["div", "column"], panel.values_at("kind", "display")
    palette = panel.fetch("children").fetch(1)
    assert_equal ["div", "row"], palette.values_at("kind", "display")
    tiles = palette.fetch("children")
    assert_equal %w[#ff0000 #00ff00 #0000ff #ffff00 #000000 #ffffff], tiles.map { |node| node.fetch("tooltip") }
    assert_equal tiles.map { |node| node.fetch("tooltip")[1..].hex }, tiles.map { |node| node.dig("style", "background") }
  ensure
    app&.close
  end
end
