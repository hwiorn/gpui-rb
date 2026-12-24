# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class NativeAnimatedContentTest < Minitest::Test
  # allium:GPUI/ScopeMotion
  def test_live_easing_is_lazy_and_preserves_exact_multisegment_progress
    seen = []
    base = GPUI::Animation.new(duration_ms: 250, easing: ->(t) { seen << t; t**2 })
    second = base.with_easing { |t| seen << -t; t * 2 }
    session = GPUI::Session.new do |ui|
      ui.with_animations(key: "line", animations: [base.with_steps(8), second.repeat],
                         frames: [0, 10, 20].map { |width| GPUI.style(width:) }) { |box| box.text("Line") }
    end
    timings = JSON.parse(session.snapshot).dig("children", 0, "plan", "animations")
    first, last = timings.map { |timing| timing.fetch("easing") }
    assert_equal 8, timings.first.fetch("steps")
    assert_equal "repeat", timings.last.fetch("playback")
    assert_empty seen
    assert_equal 0.125**2, dispatch(session, :motion_easing, first, 0, 0.125)
    assert_equal 1.25, dispatch(session, :motion_easing, last, 1, 0.625)
    assert_equal [0.125, -0.625], seen
    assert_raises(ArgumentError) { dispatch(session, :motion_easing, first, 2, 0.0) }
    session.snapshot
    assert_nil dispatch(session, :motion_easing, first, 0, 0.25)
    assert_equal 2, seen.length
  end

  def test_no_ambiguous_arguments_or_invalid_live_curves
    timing = GPUI::Animation.new(duration_ms: 60)
    [-> {}, ->(_t, _other) {}, ->(t:) { t }, proc {}].each do |invalid|
      assert_raises(ArgumentError) { timing.with_easing(invalid) }
    end
    assert_raises(ArgumentError) { timing.with_easing(:linear) { |t| t } }
    assert_raises(ArgumentError) { timing.with_easing }
    [-0.1, 1.1, Float::INFINITY, Float::NAN, "0"].each do |bad|
      assert_raises(ArgumentError) { GPUI::Animation.evaluate(->(_t) { flunk }, bad) }
    end
    [-4.1, 4.1, Float::INFINITY, Float::NAN, "0", nil].each do |bad|
      assert_raises(ArgumentError) { GPUI::Animation.evaluate(->(_t) { bad }, 0.0) }
    end
    assert_equal(-4.0, GPUI::Animation.evaluate(->(_t) { -4 }, 0.0))
    assert_equal 4.0, GPUI::Animation.evaluate(->(_t) { 4 }, 1.0)
    assert_equal :linear, timing.easing
  end

  def test_functional_mapping_sees_the_original_content_and_native_spring_position
    samples = []
    mapper = lambda do |element|
      samples << element
      GPUI.style(width: (element.position * 100).round, background: "#123456")
    end
    timing = GPUI::Animation.new(duration_ms: 100)
    session = GPUI::Session.new do |ui|
      ui.with_animation(key: "single", animation: timing, map_element: mapper) { |box| box.text("Single") }
      ui.with_animations(key: "pair", animations: [timing, timing], map_element: mapper) { |box| box.text("Pair") }
      ui.with_spring(key: "spring", target: 1, map_element: mapper) { |box| box.text("Spring") }
    end
    children = JSON.parse(session.snapshot).fetch("children")
    assert_empty samples
    children.zip([[0, 0.5], [1, 0.25], [0, 1.125]]).each do |node, (segment, progress)|
      refute node.key?("map_element")
      style = JSON.parse(dispatch(session, :motion_map, node.fetch("map_frame"), segment, progress))
      assert_equal({ "width" => ((segment + progress) * 100).round, "background" => 0x123456 }, style)
      element = samples.last
      assert_instance_of GPUI::MotionElement, element
      assert_predicate element, :frozen?
      assert_instance_of GPUI::Layout, element.content
      assert_equal node.dig("child", "children", 0, "content"), element.content.children.first.content
      assert_equal [segment, progress, segment + progress], [element.segment, element.progress, element.position]
    end
  end

  def test_live_mapping_and_easing_are_read_only_and_keep_subscriptions
    scale = GPUI.state(1)
    curve = ->(t) { t * scale.value }
    mapper = ->(element) { GPUI.style(width: (element.position * 10 * scale.value).round) }
    session = GPUI::Session.new do |ui|
      animation = GPUI::Animation.new(duration_ms: 100, easing: curve)
      ui.with_animation(key: "a", animation:, map_element: mapper) { |box| box.text("Name") }
    end
    session.start
    node = JSON.parse(session.snapshot).fetch("children").first
    easing = node.dig("plan", "animation", "easing")
    map = node.fetch("map_frame")
    assert_equal 0.5, dispatch(session, :motion_easing, easing, 0, 0.5)
    assert_equal 5, JSON.parse(dispatch(session, :motion_map, map, 0, 0.5)).fetch("width")
    scale.value = 2
    assert session.busy?
    curve = ->(_t) { scale.value = 5 }
    mapper = ->(_element) { scale.value = 5 }
    node = JSON.parse(session.snapshot).fetch("children").first
    assert_nil dispatch(session, :motion_map, map, 0, 0.5)
    assert_raises(RuntimeError) { dispatch(session, :motion_easing, node.dig("plan", "animation", "easing"), 0, 0.5) }
    assert_raises(RuntimeError) { dispatch(session, :motion_map, node.fetch("map_frame"), 0, 0.5) }
    assert_equal 2, scale.value
    session.close
    assert_nil dispatch(session, :motion_map, node.fetch("map_frame"), 0, 0.5)
  ensure
    session&.close
  end

  def test_bad_dynamic_mappings_and_recursive_calls_fail_without_poisoning_the_next_sample
    mode = :recursive
    session = hook = nil
    mapper = lambda do |_element|
      case mode
      when :recursive then dispatch(session, :motion_map, hook, 0, 0.5)
      when :invalid then "raw"
      when :valid then GPUI.style(radius: 5)
      end
    end
    session = GPUI::Session.new do |ui|
      ui.with_spring(key: "spring", target: 1, map_element: mapper) { |box| box.text("Spring") }
    end
    hook = JSON.parse(session.snapshot).dig("children", 0, "map_frame")
    assert_raises(RuntimeError) { dispatch(session, :motion_map, hook, 0, 0.5) }
    mode = :invalid
    assert_raises(TypeError) { dispatch(session, :motion_map, hook, 0, 0.5) }
    mode = :valid
    assert_equal({ "radius" => 5 }, JSON.parse(dispatch(session, :motion_map, hook, 0, 0.5)))
    assert_raises(ArgumentError) { dispatch(session, :motion_map, hook, -1, 0.5) }
    assert_raises(ArgumentError) { dispatch(session, :motion_map, hook, 0, Float::NAN) }
  end

  def test_live_buttons_reuse_focus_only_while_visible_and_activate_the_latest_frame
    clicks = []
    session, hook = buttons do |frame|
      next if frame.progress.zero?

      frame.row do |row|
        row.button("Action", focus_key: :action, style: GPUI.style(width: 120)) { clicks << row.progress }
      end
    end
    first = button(session, hook, 0.25)
    current = button(session, hook, 0.5)
    assert_equal "Action", current.fetch("label")
    assert_equal first.fetch("id"), current.fetch("id")
    assert_equal first.fetch("focus_key"), current.fetch("focus_key")
    session.update(current.fetch("id"))
    assert_equal [0.5], clicks
    assert_nil dispatch(session, :motion_frame, hook, 0, 0.75)
    hook = JSON.parse(session.snapshot).dig("children", 0, "render_frame")
    retired = button(session, hook, 0.75)
    assert_nil dispatch(session, :motion_frame, hook, 0, 0.0)
    refute_equal retired.fetch("id"), button(session, hook, 1.0).fetch("id")
    session.update(retired.fetch("id"))
    assert_equal [0.5], clicks
  end

  def test_disabled_and_failed_frames_cannot_activate_actions
    clicks = []
    session, hook = buttons do |frame|
      frame.row do |row|
        row.button("Check", disabled: frame.progress.zero?) { clicks << frame.progress }
        raise IOError, "repaint failed" if frame.progress == 1.0
      end
    end
    session.update(button(session, hook, 0.0).fetch("id"))
    assert_empty clicks
    hook = JSON.parse(session.snapshot).dig("children", 0, "render_frame")
    previous = button(session, hook, 0.25)
    assert_raises(IOError) { dispatch(session, :motion_frame, hook, 0, 1.0) }
    session.update(previous.fetch("id"))
    assert_empty clicks
  end

  def test_visual_faces_cannot_sneak_in_a_nested_action
    controls = false
    session = GPUI::Session.new do |ui|
      ui.button("Outer", appearance: ->(face) do
        face.with_spring(key: "marker", target: 1, render_frame: ->(frame) do
          controls ? frame.button("Inner") {} : frame.text("Label")
        end)
      end) {}
    end
    hook = JSON.parse(session.snapshot).dig("children", 0, "appearance", "children", 0, "render_frame")
    assert_includes dispatch(session, :motion_frame, hook, 0, 0.5), "Label"
    controls = true
    assert_raises(ArgumentError) { dispatch(session, :motion_frame, hook, 0, 0.5) }
  end

  def test_dynamic_buttons_respect_clickable_div_and_pointer_surface_faces
    body = ->(frame) { frame.button("Inner") {} }
    session = GPUI::Session.new do |ui|
      ui.div(on_click: -> {}) { |face| face.with_spring(key: "div", target: 1, render_frame: body) }
      ui.interactive(on_press: ->(_event) {}) do |face|
        face.with_spring(key: "pointer", target: 1, render_frame: body)
      end
      ui.div { |box| box.with_spring(key: "outer", target: 1, render_frame: body) }
    end
    div, interactive, ordinary = JSON.parse(session.snapshot).fetch("children")
    hooks = [div, interactive.fetch("child")].map { |face| face.dig("children", 0, "render_frame") }
    hooks.each { |hook| assert_raises(ArgumentError) { dispatch(session, :motion_frame, hook, 0, 0.5) } }
    assert_includes dispatch(session, :motion_frame, ordinary.dig("children", 0, "render_frame"), 0, 0.5), "Inner"
  end

  def test_frame_subscriptions_retire_with_the_visible_content
    first, second = GPUI.state("One"), GPUI.state("Two")
    session, hook = buttons { |frame| frame.text((frame.progress.zero? ? first : second).value) }
    session.start
    assert_includes dispatch(session, :motion_frame, hook, 0, 0.0), "One"
    assert_includes dispatch(session, :motion_frame, hook, 0, 1.0), "Two"
    first.value = "Retired"
    refute session.busy?
    second.value = "Visible"
    assert session.busy?
  ensure
    session&.close
  end

  def test_content_composes_inline_siblings_with_live_pointer_and_measured_paint
    clicks = []
    session, hook = buttons do |frame|
      frame.row do |line|
        line.text("Before")
        line.content do |ui|
          ui.div(display: :column) do |panel|
            panel.interactive(on_press: ->(event) { clicks << [line.progress, event.x] }) do |area|
              area.measured_canvas(prepaint: ->(b) { b.width * line.progress }) do |pen, bounds, width|
                pen.rect(0, 0, width, bounds.height, fill: "#265fa8")
              end
            end
          end
          ui.button("Apply", focus_key: :apply) { clicks << :apply }
        end
        line.text("After")
      end
    end
    fetch = lambda do |progress|
      JSON.parse(dispatch(session, :motion_frame, hook, 0, progress)).dig("children", 0, "children")
    end
    first = fetch.call(0.25)
    assert_equal %w[text div button text], first.map { |child| child.fetch("kind") }
    surface = first.dig(1, "children", 0)
    canvas = surface.dig("child", "children", 0)
    args = [canvas.fetch("hook"), canvas.fetch("generation"), [0, 0, 80, 16]]
    assert session.canvas_prepaint(*args)
    assert_equal 20, JSON.parse(session.canvas_paint(*args)).dig("shapes", 0, "width")
    session.canvas_prepaint(*args)
    current = fetch.call(0.75)
    assert_nil session.canvas_paint(*args)
    assert_equal first.dig(2, "focus_key"), current.dig(2, "focus_key")
    session.pointer(surface.fetch("id"), :press, [4, 1, 0, 0], :left, 0)
    assert_empty clicks
    session.pointer(current.dig(1, "children", 0, "id"), :press, [9, 1, 0, 0], :left, 0)
    assert_equal [[0.75, 9]], clicks
  end

  def test_live_motion_does_not_keep_nested_viewports_outside_a_measured_row
    session, hook = buttons do |sample|
      sample.content do |ui|
        ui.container_query { |container| container.text("Outside row") }
      end
    end
    error = assert_raises(ArgumentError) { dispatch(session, :motion_frame, hook, 0, 0.5) }
    assert_match(/viewport/, error.message)
  ensure
    session&.close
  end

  def test_content_builder_expires_after_success_and_failure_and_rejects_unknown_nodes
    retained = frame = nil
    mode = :ok
    session, hook = buttons do |sample|
      frame = sample
      sample.content do |ui|
        retained = ui
        case mode
        when :ok then ui.text("Visible")
        when :empty then Object.new
        when :invalid then ui.children << Object.new
        when :error then raise IOError, "compose failed"
        end
      end
    end
    assert_includes dispatch(session, :motion_frame, hook, 0, 0.5), "Visible"
    assert_kind_of GPUI::Builder, retained
    assert_raises(RuntimeError) { frame.content { flunk } }
    assert_raises(RuntimeError) { retained.text("Too late") }
    %i[empty invalid].each do |failure|
      mode = failure
      assert_raises(ArgumentError) { dispatch(session, :motion_frame, hook, 0, 0.5) }
    end
    mode = :error
    assert_raises(IOError) { dispatch(session, :motion_frame, hook, 0, 0.5) }
    assert_raises(RuntimeError) { retained.button("Too late") {} }
    mode = :ok
    assert_includes dispatch(session, :motion_frame, hook, 0, 0.5), "Visible"
  end

  def test_content_shares_count_depth_and_label_limits_with_the_entire_frame
    deep = ->(ui) { ui.div { |child| child.text("Deep") } }
    7.times do
      previous = deep
      deep = ->(ui) { ui.div(&previous) }
    end
    [
      ->(ui) { ui.div { |inner| 63.times { inner.text("Limit") } } },
      ->(ui) { ui.button("x" * 4097) {} },
      ->(ui) { ui.div { |inner| inner.text("x" * 4097) } },
      deep
    ].each do |invalid|
      session, hook = buttons { |frame| frame.column { |line| line.content(&invalid) } }
      assert_raises(RangeError) { dispatch(session, :motion_frame, hook, 0, 0.5) }
    end
    session, hook = buttons { |frame| frame.content }
    assert_raises(ArgumentError) { dispatch(session, :motion_frame, hook, 0, 0.5) }
  end

  def test_visual_content_retains_passive_svg_but_cannot_smuggle_interactions
    svg = '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><path d="M0 0L8 8"/></svg>'
    compose = ->(ui) { ui.div { |panel| panel.svg_data(svg) } }
    session = GPUI::Session.new do |ui|
      ui.button("Outer", appearance: ->(face) do
        face.with_spring(key: "icon", target: 1, render_frame: ->(frame) { frame.content(&compose) })
      end) {}
    end
    hook = JSON.parse(session.snapshot).dig("children", 0, "appearance", "children", 0, "render_frame")
    node = JSON.parse(dispatch(session, :motion_frame, hook, 0, 0.25))
    assert_equal "svg", node.dig("children", 0, "children", 0, "kind")
    [
      ->(ui) { ui.div { |box| box.button("Nested") {} } },
      ->(ui) { ui.interactive(on_press: ->(_event) {}) { |face| face.text("Nested") } },
      ->(ui) { ui.row { |line| line.div(on_click: -> {}) {} } }
    ].each do |invalid|
      compose = invalid
      assert_raises(ArgumentError) { dispatch(session, :motion_frame, hook, 0, 0.5) }
    end
  end

  def test_failed_content_retires_current_and_partial_control_tokens
    hits = []
    mode = :normal
    session, hook = buttons do |frame|
      frame.content do |ui|
        ui.div(on_click: -> { hits << :div }) { |line| line.text("Tap") }
        ui.button("Action") { hits << :button }
        ui.children << :unknown if mode == :invalid
      end
    end
    previous = JSON.parse(dispatch(session, :motion_frame, hook, 0, 0.5)).fetch("children")
    mode = :invalid
    assert_raises(ArgumentError) { dispatch(session, :motion_frame, hook, 0, 0.75) }
    session.div_click(previous.dig(0, "click"))
    session.update(previous.dig(1, "id"))
    assert_empty hits
  end

  def test_failed_map_retires_previous_content_before_replacement_render
    enabled = GPUI.state(false)
    fail_map = false
    session = GPUI::Session.new do |ui|
      ui.with_spring(key: "check", target: 1,
                     map_element: ->(_element) { fail_map ? Object.new : GPUI.style(width: 120) },
                     render_frame: ->(frame) { frame.content { |body| body.checkbox("Enable", enabled) } })
    end
    node = JSON.parse(session.snapshot).fetch("children").first
    dispatch(session, :motion_map, node.fetch("map_frame"), 0, 0.25)
    control = JSON.parse(dispatch(session, :motion_frame, node.fetch("render_frame"), 0, 0.25)).fetch("children").first
    assert_equal "button", control.fetch("kind")
    fail_map = true
    assert_raises(TypeError) { dispatch(session, :motion_map, node.fetch("map_frame"), 0, 0.5) }
    session.update(control.fetch("id"))
    refute enabled.value
  end

  def test_passive_image_placeholder_in_content_cannot_hide_a_button
    session = GPUI::Session.new do |ui|
      ui.button("Outer", appearance: ->(face) do
        face.with_spring(key: "marker", target: 1, render_frame: ->(frame) do
          frame.content do |body|
            fallback = body.image_content { |inside| inside.button("Inner") {} }
            body.image("missing-motion.png", fallback:)
          end
        end)
      end) {}
    end
    hook = JSON.parse(session.snapshot).dig("children", 0, "appearance", "children", 0, "render_frame")
    assert_raises(ArgumentError) { dispatch(session, :motion_frame, hook, 0, 0.25) }
  end

  def test_nested_control_faces_are_passive_inside_otherwise_interactive_content
    session, hook = buttons do |frame|
      frame.content do |body|
        body.div do |box|
          box.button("Outer", appearance: ->(face) do
            fallback = face.image_content { |inside| inside.button("Inner") {} }
            face.image("missing-motion.png", fallback:)
          end) {}
        end
      end
    end
    assert_raises(ArgumentError) { dispatch(session, :motion_frame, hook, 0, 0.5) }
  end

  def test_visual_svg_transforms_only_dispatch_the_visible_frame
    svg = '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><path d="M0 0L8 8"/></svg>'
    session = GPUI::Session.new do |ui|
      ui.button("Outer", appearance: ->(face) do
        face.with_spring(key: "icon", target: 1, render_frame: ->(frame) do
          frame.content do |body|
            body.svg_data(svg, duration_ms: 300, rotation: 0.5, easing: ->(t) { frame.progress * t })
          end
        end)
      end) {}
    end
    hook = JSON.parse(session.snapshot).dig("children", 0, "appearance", "children", 0, "render_frame")
    fetch = lambda do |progress|
      JSON.parse(dispatch(session, :motion_frame, hook, 0, progress)).dig("children", 0, "transform")
    end
    old = fetch.call(0.25)
    assert_equal 0.125, dispatch(session, :motion_easing, old.fetch("easing"), 0, 0.5)
    current = fetch.call(0.75)
    assert_equal old.fetch("live_id"), current.fetch("live_id")
    assert_nil dispatch(session, :motion_easing, old.fetch("easing"), 0, 0.5)
    assert_equal 0.375, dispatch(session, :motion_easing, current.fetch("easing"), 0, 0.5)
  end

  def test_one_time_map_mounts_the_actual_child_once_before_all_three_timing_modes
    source = []
    slots = []
    mapper = GPUI.map_element do |child, body|
      source << child.content
      slots << child
      body.row(gap: 4) do |row|
        row.text("Before")
        row.div { |box| child.mount(box) }
        row.text("After")
      end
    end
    timing = GPUI::Animation.new(duration_ms: 100)
    frames = [GPUI.style(width: 10), GPUI.style(width: 40)]
    tree = GPUI.build do |ui|
      ui.with_animation(key: "one", animation: timing, from: frames.first, to: frames.last, map_element: mapper) do |body|
        body.text("Single")
      end
      ui.with_animations(key: "chain", animations: [timing, timing], frames: [*frames, frames.first],
                         map_element: mapper) { |body| body.button("Chain") {} }
      ui.with_spring(key: "spring", target: 1, frames: frames, map_element: mapper) { |body| body.text("Spring") }
    end
    assert_predicate mapper, :frozen?
    assert_equal 3, source.size
    tree.children.each_with_index do |motion, index|
      assert_nil motion.map_element
      prefix, mounted, suffix = motion.child.children.first.children
      assert_equal ["Before", "After"], [prefix.content, suffix.content]
      assert_same source.fetch(index), mounted.children.fetch(0)
      assert_predicate mounted.children, :frozen?
    end
    GPUI.build do |ui|
      slots.each do |expired|
        assert_raises(RuntimeError) { expired.mount(ui) }
        assert_raises(RuntimeError) { expired.content }
      end
    end
  end

  def test_identity_map_and_replacement_never_duplicate_or_retain_old_actions
    hits = []
    calls = 0
    initial = nil
    replace = false
    mapper = GPUI.map_element do |child, body|
      calls += 1
      initial = child.content
      if replace
        body.button("Replacement") { hits << :new }
      else
        child.mount(body)
      end
    end
    motion = nil
    session = GPUI::Session.new do |ui|
      motion = ui.with_spring(key: "identity", target: 1, map_element: mapper,
                              render_frame: ->(frame) { frame.text("Sample") }) do |original|
        original.button("Original") { hits << :old }
      end
    end
    node = JSON.parse(session.snapshot).fetch("children").first
    assert_same initial, motion.child
    assert_equal ["Original"], node.dig("child", "children").map { |button| button.fetch("label") }
    refute node.key?("map_frame")
    refute node.key?("map_element")
    3.times { |i| dispatch(session, :motion_frame, node.fetch("render_frame"), 0, i / 2.0) }
    assert_equal 1, calls
    old_id = node.dig("child", "children", 0, "id")
    session.update(old_id)
    assert_equal [:old], hits
    assert_equal 2, calls
    replace = true
    current = JSON.parse(session.snapshot).dig("children", 0, "child", "children")
    assert_equal ["Replacement"], current.map { |button| button.fetch("label") }
    session.update(old_id)
    assert_equal [:old], hits
    session.update(current.first.fetch("id"))
    assert_equal [:old, :new], hits
  end

  def test_invalid_one_time_maps_cannot_escape_or_partially_attach_the_child
    assert_raises(ArgumentError) { GPUI.map_element }
    assert_raises(ArgumentError) { GPUI.map_element { |_child| nil } }
    assert_raises(ArgumentError) { GPUI.map_element { |_child, body:| body } }
    expired = nil
    tree = GPUI.build do |ui|
      build = lambda do |&mapper|
        ui.with_spring(key: "guard", target: 1, frames: [GPUI.style(width: 1), GPUI.style(width: 2)],
                       map_element: GPUI.map_element(&mapper)) { |box| box.button("Secret") {} }
      end
      assert_raises(ArgumentError) { build.call { |_child, _body| Object.new } }
      assert_raises(TypeError) { build.call { |child, _body| child.mount("elsewhere") } }
      assert_raises(ArgumentError) { build.call { |child, body| child.mount(body); child.mount(body) } }
      assert_raises(ArgumentError) { build.call { |child, body| child.mount(ui); body.text("Detached") } }
      assert_raises(ArgumentError) { build.call { |child, body| body.div(on_click: -> {}) { |face| child.mount(face) } } }
      assert_raises(IOError) do
        build.call do |child, body|
          expired = child
          child.mount(body)
          raise IOError, "map failed"
        end
      end
      assert_raises(RuntimeError) { expired.mount(ui) }
      assert_empty ui.children
    end
    assert_empty tree.children
  end

  private

  def dispatch(session, method, hook, segment, progress)
    session.public_send(method, hook.fetch("hook"), hook.fetch("generation"), segment, progress)
  end

  def buttons(&renderer)
    session = GPUI::Session.new do |ui|
      ui.with_spring(key: "control", target: 1, render_frame: renderer)
    end
    [session, JSON.parse(session.snapshot).dig("children", 0, "render_frame")]
  end

  def button(session, hook, progress)
    JSON.parse(dispatch(session, :motion_frame, hook, 0, progress)).dig("children", 0, "children", 0)
  end
end
