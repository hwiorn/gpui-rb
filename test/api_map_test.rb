# frozen_string_literal: true

require "minitest/autorun"
require_relative "../script/api_map"

class ApiMapTest < Minitest::Test
  ITEMS = [["App", "function", "beep"], ["App", "function", "restart"], ["Styled", "trait item", "m_neg_1_2"], ["Scene", "field", "quads"]].freeze
  GUIDE = "| `App` | `restart` | Omitted | ends the process |\n| `Scene` | * | Rust | renderer |\n"

  def problems(items: ITEMS, used: ["App::beep"], source: "cx.beep();", guide: GUIDE)
    ApiMap.problems(items, used, ApiMap::Usage.new(source), ApiMap.decisions(guide))
  end

  # allium:GPUI/ApiMap
  def test_only_real_uses_count
    uses = ->(source, owner, kind, name) { ApiMap::Usage.new(source).uses?(owner, kind, name) }
    assert uses.call("cx.beep()", "App", "function", "beep")
    assert uses.call("view.map(App::beep)", "App", "function", "beep")
    ["// cx.beep()", "/* cx.beep() */", 'call("cx.beep()")', "fn beep() {}", "let beep = 1;", "mod beep;", "x.beep = 1"].each do |source|
      refute uses.call(source, "App", "function", "beep"), source
    end
    assert uses.call("let quote = '\"'; cx.beep(); // \"", "App", "function", "beep"), "a quote character opens no string"
    assert uses.call("MenuItem::Action { .. }", "MenuItem", "variant", "Action")
    assert uses.call("use gpui::FlexDirection::{Row, RowReverse};", "FlexDirection", "variant", "RowReverse")
    refute uses.call("Edit::Action", "MenuItem", "variant", "Action"), "another owner has the same variant"
    assert uses.call("impl gpui::Render for View { fn render(&self) {} }", "Render", "trait item", "render")
    refute uses.call("fn render() {}", "Render", "trait item", "render")
    assert uses.call("Options { icon: None }", "Options", "field", "icon")
    refute uses.call("Icon { size, ..icon }", "Options", "field", "icon"), "a spread names a variable"
    refute uses.call("use crate::shutdown::{Next, Shutdown};", "App", "function", "shutdown"), "a path names a module"
    refute uses.call("let next = crate::beep::START;", "App", "function", "beep")
    assert uses.call("list.map(Vec::<u8>::len)", "Vec", "function", "len")
  end

  # allium:GPUI/ApiMap
  def test_every_item_is_used_a_preset_or_decided
    assert_empty problems
  end

  # allium:GPUI/ApiMap
  def test_an_undecided_item_is_a_problem
    assert_equal ["App::shout has no decision in docs/api-map.md"], problems(items: ITEMS + [["App", "function", "shout"]])
  end

  # allium:GPUI/ApiMapLoss
  def test_a_name_the_bridge_stops_using_is_a_problem
    found = problems(source: "")
    assert_equal 2, found.length
    assert_includes found.last, "beep was used by the bridge and is gone"
  end

  # allium:GPUI/ApiMap
  def test_stale_double_and_unexplained_decisions_are_problems
    assert_equal ["App::gone is decided but GPUI does not have it"], problems(guide: GUIDE + "| `App` | `gone` | Rust | x |\n")
    assert_includes problems(guide: GUIDE + "| `Scene` | * | Rust | again |\n").first, "decided twice"
    assert_raises(ArgumentError) { problems(guide: "| `App` | * | Later | x |\n") }
    assert_raises(ArgumentError) { problems(guide: "| `App` | * | Rust | |\n") }
  end

  # allium:GPUI/ApiMap
  def test_ruby_names_in_the_guide_must_exist
    assert_empty ApiMap.missing_ruby("`GPUI::Desktop#copy` `GPUI.run`")
    assert_equal ["GPUI::Desktop#sing in docs/api-map.md does not exist", "GPUI::Choir in docs/api-map.md does not exist"],
                 ApiMap.missing_ruby("`GPUI::Desktop#sing` `GPUI::Choir#sing`")
  end

  # allium:GPUI/ApiMap
  def test_only_sizes_are_presets
    %w[m_4 px_neg_1_12 max_w_full rounded_tl_lg shadow_2xl gap_x_px w_1p5 border_b_2 text_decoration_0].each { |name| assert_match ApiMap::PRESET, name }
    %w[border_dashed text_ellipsis_start flex_auto_x size overflow_x_hidden rounded_b].each { |name| refute_match ApiMap::PRESET, name }
  end

  # allium:GPUI/ApiMap
  def test_rustdoc_items_follow_reexports_and_visibility
    item = ->(id, name, inner, visibility = "public") { [id.to_s, { "id" => id, "name" => name, "inner" => inner, "visibility" => visibility }] }
    index = [
      item.call(0, "gpui", { "module" => { "items" => [1, 2] } }), item.call(1, nil, { "use" => { "id" => 3, "is_glob" => true, "name" => "app", "source" => "app" } }),
      item.call(2, "hidden", { "function" => {} }, "crate"), item.call(3, "app", { "module" => { "items" => [4] } }, "crate"),
      item.call(4, "App", { "struct" => { "kind" => { "plain" => { "fields" => [5] } }, "impls" => [6] } }), item.call(5, "secret", { "struct_field" => {} }, "default"),
      item.call(6, nil, { "impl" => { "trait" => nil, "items" => [7] } }), item.call(7, "beep", { "function" => {} })
    ].to_h
    assert_equal "(types) | struct | App\nApp | function | beep\n", ApiMap::Rustdoc.new({ "root" => 0, "index" => index }).to_s
  end

  # allium:GPUI/ApiMapLoss
  def test_a_loss_under_a_wildcard_row_is_a_problem
    items = [["Scene", "function", "draw"]]
    guide = "| `Scene` | * | Rust | renderer |\n"
    assert_empty problems(items:, used: ["Scene::draw"], source: "scene.draw()", guide:)
    found = problems(items:, used: ["Scene::draw"], source: "", guide:)
    assert_equal 1, found.length
    assert_includes found.first, "Scene::draw was used by the bridge and is gone"
    assert_includes found.first, "a row of its own"
  end

  # allium:GPUI/ApiMap
  def test_new_items_under_a_wildcard_row_are_named
    decisions = ApiMap.decisions(GUIDE)
    fresh = ITEMS + [["Scene", "field", "paths"], ["App", "function", "shout"]]
    assert_equal ["Scene::paths"], ApiMap.unseen(ITEMS, fresh, decisions)
  end

  # allium:GPUI/ApiMap
  def test_linux_items_are_part_of_the_map
    items = ApiMap.parse(File.read(ApiMap::LINUX))
    assert_includes items, ["App", "function", "read_from_primary"]
    assert_empty items & ApiMap.parse(File.read(ApiMap::ITEMS)), "rustdoc on macOS lists these already"
  end
end
