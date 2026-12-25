# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class WindowFeaturesTest < Minitest::Test
  def frame(**options, &render)
    JSON.parse(GPUI::Session.new(**options, &render).snapshot)
  end

  def test_explicit_position_copies_inputs_and_preserves_defaults
    xy = [-32, 80]
    min = [320, 160]
    features = GPUI::WindowFeatures.new(position: xy, min_size: min, titlebar: :transparent,
                                        movable: false, minimizable: false, titlebar_drag: true)
    xy.clear
    min.clear
    opts = frame(features:, size: [600, 400]) { |ui| ui.text("Position") }.fetch("window").fetch("features")
    assert_equal [-32, 80], opts["position"]
    assert_equal [320, 160], opts["min_size"]
    assert_equal "transparent", opts["titlebar"]
    assert_equal false, opts["movable"]
    assert_equal false, opts["minimizable"]
    assert_equal true, opts["titlebar_drag"]
    refute frame { |s| s.text("Default") }.fetch("window").key?("features")
  end

  def test_full_anchor_grid_and_layer_shell_are_typed_before_launch
    %i[top_left top_center top_right left_center center right_center bottom_left bottom_center bottom_right].each do |anchor|
      opts = GPUI::WindowFeatures.new(anchor:, offset: [-10, 24], display: 0, kind: :popup, focus: false)
      data = frame(size: [235, 125], features: opts) { |ui| ui.text("Popup") }.fetch("window").fetch("features")
      assert_equal anchor.to_s, data.fetch("anchor")
      assert_equal [-10, 24], data.fetch("offset")
      assert_equal 0, data.fetch("display")
      refute data.fetch("focus")
    end

    features = GPUI::WindowFeatures.new(kind: :layer_shell, titlebar: :hidden, background: :transparent)
    window = frame(features:) { |ui| ui.text("Clock") }.fetch("window")
    assert_equal "layer_shell", window.fetch("features").fetch("kind")
  end

  # allium:GPUI/LayerShellPlacement
  def test_layer_shell_windows_describe_their_place
    klass = GPUI::WindowFeatures
    options = { layer: :top, edges: %i[top left right], margin: [4, 8, 0, 8], reserve: 32, reserve_edge: :top, keyboard: :exclusive, namespace: "bar" }
    assert_equal options, klass.new(kind: :layer_shell, layer_shell: options).to_h.fetch(:layer_shell)
    refute klass.new(kind: :layer_shell).to_h.key?(:layer_shell)
    assert_raises(ArgumentError) { klass.new(layer_shell: { layer: :top }) }
    [{}, { layer: :middle }, { edges: [] }, { edges: %i[top top] }, { edges: [:center] }, { margin: [1, 2] }, { reserve: -2 },
     { keyboard: :always }, { namespace: "" }, { namespace: "a\0b" }, { colour: 1 }, { reserve_edge: :top }, { edges: [:left], reserve_edge: :top }].each do |bad|
      assert_raises(ArgumentError, TypeError, bad.inspect) { klass.new(kind: :layer_shell, layer_shell: bad) }
    end
  end

  # allium:GPUI/WindowIcon
  def test_windows_can_have_an_icon
    pixel = "P6 1 1 255\n\xFF\x00\x00".b
    assert_equal pixel.unpack1("H*"), GPUI::WindowFeatures.new(icon: pixel).to_h.fetch(:icon)
    assert_raises(ArgumentError) { GPUI::WindowFeatures.new(icon: "text") }
    assert_raises(TypeError) { GPUI::WindowFeatures.new(icon: 1) }
  end

  def test_invalid_combinations_types_and_ranges_fail_before_open
    klass = GPUI::WindowFeatures
    [{ kind: :menu }, { titlebar: :white }, { decorations: :custom }, { background: :red }, { anchor: :other },
     { offset: [0, 0] }, { position: [1, 2], anchor: :center }, { min_size: [0, 0] }, { min_size: [1, 65_536] },
     { display: -1 }, { position: [0, 16_777_217] }].each do |opts|
      assert_raises(ArgumentError) { klass.new(**opts) }
    end
    [{ position: [1] }, { min_size: ["1", 22] }, { focus: :yes }, { display: false }, { movable: 1 }].each do |opts|
      assert_raises(TypeError) { klass.new(**opts) }
    end
    assert_raises(TypeError) { frame(features: false) { |ui| ui.text("No") } }
    assert_raises(ArgumentError) { frame(features: klass.new(anchor: :center)) { |ui| ui.text("No") } }
  end

  def test_embedded_views_copy_text_and_get_nonconflicting_stable_slots
    text = +"Text <em>is plain</em>"
    session = GPUI::Session.new do |ui|
      ui.native_view(:web, text, width: 360, height: 200)
      ui.native_view(:text, "Type here", width: 220, height: 90)
    end
    one = JSON.parse(session.snapshot).fetch("children")
    assert_equal %w[native_view native_view], one.map { |n| n["kind"] }
    assert_equal %w[web text], one.map { |n| n["content_type"] }
    assert_equal [1, 2], one.map { |n| n["id"] }
    assert_equal one, JSON.parse(session.snapshot).fetch("children")
    assert_equal 360, one.first["width"]
    assert_equal 90, one.last["height"]
    node = GPUI.build { |ui| ui.native_view(:web, text, width: 360, height: 200) }.children.first
    text.clear
    assert_equal "Text <em>is plain</em>", node.content
    assert_predicate node.content, :frozen?
    assert_includes [true, false], GPUI::WindowFeatures.native_views?
  end

  def test_bad_embedded_payload_rejected
    [[42, 10, 10], ["bad\0text", 10, 10], ["\xff".b, 10, 10], ["z" * 65_537, 10, 10],
     ["a", 0, 200], ["b", 10, 65_536], ["d", 128, :bad]].each do |text, w, h|
      assert_raises(ArgumentError, TypeError) { GPUI.build { |ui| ui.native_view(:text, text, width: w, height: h) } }
    end
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.native_view(:url, "x", width: 2, height: 2) } }
  end
end
