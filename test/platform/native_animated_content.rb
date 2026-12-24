# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeAnimatedContentPlatformTest < Minitest::Test
  # allium:GPUI/ScopeMotion
  def test_native_easing_drives_mapped_content_and_clickable_live_button
    calls, mapped, clicks = [], [], []
    timing = GPUI::Animation.new(duration_ms: 30_000).with_steps(8).with_easing do |t|
      calls << t
      0.625
    end
    drive(click: [20, 16]) do |ui|
      ui.with_animation(key: "action", animation: timing,
                        map_element: ->(element) do
                          mapped << [element.segment, element.progress]
                          GPUI.style(width: 160, background: "#265FA8")
                        end,
                        render_frame: ->(frame) do
                          frame.button("Apply", style: GPUI.style(width: 140, height: 40)) { clicks << frame.progress }
                        end)
    end
    refute_empty calls
    assert calls.all? { |t| t.between?(0.0, 1.0) && (8 * t).remainder(1).zero? }
    assert_includes mapped, [0, 0.625]
    assert_equal [0.625], clicks
  end

  def test_sequence_and_spring_maps_style_the_actual_wrapper_around_the_original_children
    samples = []
    mapper = lambda do |element|
      samples << [element.content.children.first.content, element.segment, element.position]
      GPUI.style(background: "#127860", width: 80, height: 26)
    end
    timing = GPUI::Animation.new(duration_ms: 30_000, easing: ->(_t) { 0.375 })
    plain = drive { |ui| 2.times { ui.column { |box| box.text("Title") } } }
    styled = drive do |ui|
      ui.with_animations(key: "pair", animations: [timing, timing], map_element: mapper) { |box| box.text("Pair") }
      ui.with_spring(key: "spring", target: 1.75, frames: [GPUI.style(opacity: 1)] * 3,
                     playback: :completed, map_element: mapper) { |box| box.text("Spring") }
    end
    assert_includes samples, ["Pair", 0, 0.375]
    assert_includes samples, ["Spring", 1, 1.75]
    assert_equal 2, styled.fetch("quads") - plain.fetch("quads")
  end

  def test_native_schema_rejects_ambiguous_maps_and_invalid_live_hooks
    session = GPUI::Session.new do |ui|
      timing = GPUI::Animation.new(duration_ms: 100, easing: ->(t) { t })
      ui.with_animation(key: "guard", animation: timing, map_element: ->(_element) { GPUI.style(width: 20) }) {}
    end
    frame = JSON.parse(session.snapshot)
    GPUI.send(:native_validate, JSON.generate(frame))
    node = frame.fetch("children").first
    timing = node.dig("plan", "animation")
    [[node, "map_frame"], [timing, "easing"]].each do |target, key|
      original = target.fetch(key)
      [nil, {}, { "hook" => -1, "generation" => 1 }, { "hook" => 0, "generation" => 0 },
       { "hook" => 0, "generation" => 1, "pointer" => 1 }].each do |bad|
        target[key] = bad
        assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(frame)) }
      end
      target[key] = original
    end
    node["map_element"] = { "width" => 12 }
    assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(frame)) }
  end

  def test_native_callbacks_preserve_original_exceptions
    %i[easing map].each do |source|
      original = IOError.new("failure in #{source}")
      error = assert_raises(IOError) do
        drive do |ui|
          timing = GPUI::Animation.new(duration_ms: 30_000, easing: ->(t) do
            raise original if source == :easing

            t
          end)
          ui.with_animation(key: "failure", animation: timing,
                            map_element: ->(_element) do
                              raise original if source == :map

                              GPUI.style(width: 80)
                            end) { |box| box.text("Title") }
        end
      end
      assert_same original, error
    end
  end

  def test_content_click_and_measured_paint_share_the_same_native_progress
    paints, hits = [], []
    timing = GPUI::Animation.new(duration_ms: 30_000, easing: ->(_t) { 0.625 })
    drive(click: [20, 16]) do |ui|
      ui.with_animation(key: "nested", animation: timing, render_frame: ->(frame) do
        frame.content do |body|
          body.div(display: :column) do |panel|
            panel.interactive(on_press: ->(event) { hits << [frame.progress, event.button] }) do |area|
              area.measured_canvas(style: GPUI.style(width: 160, height: 48),
                                   prepaint: ->(bounds) { bounds.width * frame.progress }) do |pen, bounds, width|
                paints << [width, bounds.height]
                pen.rect(0, 0, width, bounds.height, fill: "#265FA8")
              end
            end
          end
          body.button("Sibling") { hits << :unexpected }
        end
      end)
    end
    assert_includes paints, [100.0, 48.0]
    assert_equal [[0.625, :left]], hits
  end

  def test_one_time_map_lays_out_a_wrapped_spring_and_keeps_its_button_clickable
    calls = 0
    clicks = []
    mapper = GPUI.map_element do |child, body|
      calls += 1
      body.div(display: :row, style: GPUI.style(padding: 4)) do |row|
        child.mount(row)
        row.text("Wrapped")
      end
    end
    drive(click: [20, 16]) do |ui|
      ui.with_spring(key: "button", target: 1, playback: :completed,
                     frames: [GPUI.style(width: 180), GPUI.style(width: 200)], map_element: mapper) do |original|
        original.button("Apply", style: GPUI.style(width: 110, height: 36)) { clicks << :applied }
      end
    end
    assert_operator calls, :>=, 1
    assert_equal [:applied], clicks
  end

  private

  def drive(click: nil, &block)
    original = GPUI.method(:native_run)
    scene = nil
    GPUI.define_singleton_method(:native_run) do |frames|
      if click
        test_click_keys(frames, *click, [])
      else
        scene = JSON.parse(test_draw_windows(frames, false)).first
      end
    end
    GPUI.run(&block)
    scene
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
