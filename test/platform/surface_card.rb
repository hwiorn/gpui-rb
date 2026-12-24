# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class SurfaceCardPlatformTest < Minitest::Test
  def click(x, y, keys = [], &build)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_click_keys(frames, x, y, keys) }
    GPUI.run(&build)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/NativeCard
  def test_nested_button_owns_click_and_card_retains_whitespace
    [:div, :interactive].each do |type|
      calls = []
      body = ->(card) { card.button("Open", style: GPUI.style(width: 100, height: 50)) { calls << :button } }
      build = lambda do |ui|
        style = GPUI.style(width: 320, height: 90)
        if type == :div
          ui.div(display: :row, on_click: -> { calls << :card }, active: "#123456", style:, &body)
        else
          ui.interactive(on_press: ->(_) { calls << :press }, on_release: ->(_) { calls << :release }, style:, &body)
        end
      end
      click(32, 28, &build)
      assert_equal [:button], calls
      calls.clear
      click(230, 28, &build)
      assert_equal(type == :div ? [:card] : %i[press release], calls)
    end
  end

  # allium:GPUI/NativeCard
  def test_nested_button_and_input_preserve_text_focus
    value = GPUI.state("")
    click(38, 24, ["a"]) do |ui|
      ui.div(on_click: -> { flunk "input click escaped" }) { |card| card.input(value) }
    end
    assert_equal "a", value.value
  end

  def trace(steps, &build)
    original = GPUI.method(:native_run)
    painted = nil
    GPUI.define_singleton_method(:native_run) { |frames| painted = JSON.parse(test_mouse_trace(frames, JSON.generate(steps))) }
    GPUI.run(&build)
    painted
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  SPACE = [230, 80].freeze
  CHILD = [32, 28].freeze

  def surface_events(child, *steps)
    calls = []
    trace(steps.map { |kind, button, at| [kind, button, *at] }) do |ui|
      handlers = %i[press release release_out].to_h { |name| [:"on_#{name}", ->(_) { calls << name }] }
      ui.interactive(**handlers, style: GPUI.style(width: 320, height: 90)) do |card|
        size = GPUI.style(width: 100, height: 50)
        case child
        when :input then card.input(GPUI.state(""))
        when :div then card.div(on_click: -> { calls << :click }, style: size) {}
        else card.button("Open", disabled: child == :disabled, style: size) { calls << :click }
        end
      end
    end
    calls
  end

  # allium:GPUI/NativeCard
  def test_surface_always_hears_the_release_of_its_own_press
    %i[button disabled input div].each do |child|
      steps = [[:down, :left, SPACE], [:up, :left, CHILD], [:up, :left, [600, 300]]]
      assert_equal %i[press release], surface_events(child, *steps), child
    end
  end

  # allium:GPUI/NativeCard
  def test_surface_never_hears_the_release_of_a_press_owned_by_a_child
    %i[button disabled input div].each do |child|
      assert_empty surface_events(child, [:down, :left, CHILD], [:up, :left, SPACE]), child
    end
    %i[button input].each do |child|
      assert_empty surface_events(child, [:down, :right, CHILD], [:up, :right, CHILD]), child
    end
    assert_equal [:click], surface_events(:button, [:down, :left, CHILD], [:up, :left, CHILD])
  end

  # allium:GPUI/NativeCard
  def test_child_ownership_ends_at_the_next_press_of_that_button
    steps = [[:down, :left, CHILD], [:up, :left, [600, 300]], [:down, :left, SPACE], [:up, :left, SPACE]]
    assert_equal %i[press release], surface_events(:button, *steps)
    elsewhere = [[:down, :left, CHILD], [:up, :left, [600, 300]], [:down, :left, [600, 300]], [:up, :left, SPACE]]
    assert_equal [:release], surface_events(:button, *elsewhere)
    mixed = [[:down, :left, CHILD], [:down, :right, SPACE], [:up, :right, SPACE], [:up, :left, SPACE]]
    assert_equal %i[press release], surface_events(:button, *mixed)
  end

  # allium:GPUI/NativeCard
  def test_nested_surface_press_never_reaches_the_outer_release
    calls = []
    build = lambda do |ui|
      ui.interactive(on_press: ->(_) { calls << :outer }, on_release: ->(_) { calls << :outer_up },
                     style: GPUI.style(width: 320, height: 90)) do |card|
        card.interactive(on_press: ->(_) { calls << :inner }, style: GPUI.style(width: 100, height: 50)) { |c| c.text("In") }
      end
    end
    trace([[:down, :left, *CHILD], [:up, :left, *CHILD]], &build)
    assert_equal [:inner], calls
    calls.clear
    trace([[:down, :left, *CHILD], [:up, :left, *SPACE]], &build)
    assert_equal [:inner], calls
    calls.clear
    trace([[:down, :left, *SPACE], [:up, :left, *CHILD]], &build)
    assert_equal %i[outer outer_up], calls
  end

  # allium:GPUI/NativeCard
  def test_nested_release_handlers_follow_the_surface_that_was_pressed
    heard = lambda do |inner, from, to|
      calls = []
      trace([[:down, :left, *from], [:up, :left, *to]]) do |ui|
        note = ->(name) { ->(_) { calls << name } }
        ui.interactive(on_press: note[:outer], on_release: note[:outer_up], on_release_out: note[:outer_out],
                       style: GPUI.style(width: 320, height: 90)) do |card|
          handlers = inner.to_h { |kind| [:"on_#{kind}", note[:"inner_#{kind}"]] }
          card.interactive(**handlers, style: GPUI.style(width: 100, height: 50)) { |c| c.text("In") }
        end
      end
      calls
    end
    pair = %i[press release]
    assert_equal %i[inner_press inner_release], heard.call(pair, CHILD, CHILD)
    assert_equal %i[inner_press], heard.call(pair, CHILD, SPACE)
    assert_equal %i[outer outer_up], heard.call(pair, SPACE, CHILD)
    assert_equal %i[inner_release], heard.call(%i[release key_down], CHILD, CHILD)
  end

  # Two sibling surfaces: a canvas at x 0-200 and a panel painted over its right edge at x 150-350.
  def overlap_events(canvas, panel, *steps)
    calls = []
    trace(steps) do |ui|
      build = lambda do |parent, name, kinds, box|
        parent.div(style: GPUI.style(**box)) do |place|
          handlers = kinds.to_h { |kind| [:"on_#{kind}", ->(_) { calls << :"#{name}_#{kind}" }] }
          size = GPUI.style(width: box[:width], height: box[:height])
          place.interactive(**handlers, style: size) { |face| face.text(name.to_s) }
        end
      end
      ui.div(style: GPUI.style(width: 500, height: 200)) do |stage|
        build.call(stage, :canvas, canvas, { left: 0, top: 0, width: 200, height: 100 })
        build.call(stage, :panel, panel, { left: 150, top: 20, width: 200, height: 50 })
      end
    end
    calls
  end

  # allium:GPUI/NativeCard
  def test_partly_overlapping_siblings_keep_their_own_release
    pair = %i[press release]
    both, panel, canvas = [170, 40], [300, 40], [50, 40]
    drag = ->(from, to) { [[:down, :left, *from], [:up, :left, *to]] }
    [pair, [*pair, :release_out]].each do |kinds|
      [[both, panel], [panel, both], [both, both]].each do |from, to|
        assert_equal %i[panel_press panel_release], overlap_events(pair, kinds, *drag[from, to]), [from, to].inspect
      end
    end
    assert_equal %i[canvas_press panel_release], overlap_events(pair, pair, *drag[canvas, both])
    stale = overlap_events(pair, [*pair, :release_out], *drag[both, panel], *drag[[450, 190], [460, 190]])
    assert_equal %i[panel_press panel_release], stale
  end

  # allium:GPUI/NativeCard
  def test_overlapping_siblings_with_split_handlers_both_respond
    click = [[:down, :left, 170, 40], [:up, :left, 170, 40]]
    assert_equal %i[canvas_press panel_release], overlap_events(%i[press release], %i[release], *click)
    assert_equal %i[panel_press canvas_release], overlap_events(%i[press release], %i[press], *click)
  end

  # The outer surface covers x 0-200; its child is painted at x 150-350.
  def overhang_events(child, from, to)
    calls = []
    trace([[:down, :left, *from], [:up, :left, *to]]) do |ui|
      note = ->(name) { ->(_) { calls << name } }
      ui.interactive(on_press: note[:outer], on_release: note[:outer_up], on_release_out: note[:outer_out],
                     style: GPUI.style(width: 200, height: 100)) do |card|
        card.div(style: GPUI.style(left: 150, top: 20, width: 200, height: 50)) do |place|
          size = GPUI.style(width: 200, height: 50)
          if child == :button
            place.button("Open", style: size) { calls << :click }
          else
            place.interactive(on_press: note[:inner], on_release: note[:inner_up], style: size) { |face| face.text("In") }
          end
        end
      end
    end
    calls
  end

  # allium:GPUI/NativeCard
  def test_overhanging_child_keeps_its_press_from_the_parent
    assert_empty overhang_events(:button, [300, 40], [50, 40])
    assert_equal %i[inner], overhang_events(:surface, [300, 40], [50, 40])
    assert_equal %i[outer outer_out], overhang_events(:surface, [50, 40], [300, 40])
    assert_equal %i[outer outer_up], overhang_events(:surface, [50, 40], [170, 40])
  end

  # allium:GPUI/NativeCard
  def test_press_on_an_unrelated_surface_reaches_the_inner_drop_surface
    heard = lambda do |at|
      calls = []
      trace([[:down, :left, 50, 40], [:up, :left, *at]]) do |ui|
        pair = ->(name) { { on_press: ->(_) { calls << :"#{name}_press" }, on_release: ->(_) { calls << :"#{name}_release" } } }
        ui.div(style: GPUI.style(width: 500, height: 200)) do |stage|
          stage.div(style: GPUI.style(left: 0, top: 0, width: 200, height: 100)) do |place|
            place.interactive(**pair[:canvas], style: GPUI.style(width: 200, height: 100)) { |face| face.text("Canvas") }
          end
          stage.div(style: GPUI.style(left: 150, top: 0, width: 300, height: 100)) do |place|
            place.interactive(**pair[:card], style: GPUI.style(width: 300, height: 100)) do |card|
              card.div(style: GPUI.style(left: 10, top: 20, width: 100, height: 50)) do |slot|
                slot.interactive(**pair[:inner], style: GPUI.style(width: 100, height: 50)) { |face| face.text("In") }
              end
            end
          end
        end
      end
      calls
    end
    assert_equal %i[canvas_press inner_release], heard.call([180, 40])
    assert_equal %i[canvas_press inner_release], heard.call([230, 40])
  end

  # allium:GPUI/NativeCard
  def test_child_press_stays_owned_when_a_redraw_moves_or_adds_surfaces
    moved = GPUI.state(false)
    calls = []
    trace([[:down, :left, 32, 28], [:up, :left, 230, 260]]) do |ui|
      ui.event_scope(key: "guard", capture: [:press], on_event: ->(_) { moved.value = true }) do |scope|
        scope.column do |body|
          body.interactive(on_release: ->(_) { calls << :added }, style: GPUI.style(width: 320, height: 180)) { |face| face.text("New") } if moved.value
          body.interactive(on_press: ->(_) { calls << :press }, on_release: ->(_) { calls << :release },
                           style: GPUI.style(width: 320, height: 90)) do |card|
            card.button("Open", style: GPUI.style(width: 100, height: 50)) { calls << :click }
          end
        end
      end
    end
    assert_empty calls
  end

  # Press an outer surface or its child while the callbacks of the outer one change.
  def changing_events(change, from, to, lazy: false)
    active = GPUI.state(false)
    calls = []
    note = ->(name) { ->(_) { calls << name } }
    trace([[:down, :left, *from], [:up, :left, *to]]) do |ui|
      first = ->(_) { calls << :outer; active.value = true }
      other = ->(_) { calls << :outer }
      press = active.value ? { dropped: nil, swapped: other, helper: first }.fetch(change) : first
      row = lambda do |body|
        body.interactive(on_release: note[:added], style: GPUI.style(width: 320, height: 10)) { |face| face.canvas(width: 9, height: 9) {} } if active.value && change == :helper
        body.interactive(on_press: press, on_release: note[:outer_up], style: GPUI.style(width: 320, height: 90)) do |card|
          card.interactive(on_press: note[:inner], on_release: note[:inner_up], style: GPUI.style(width: 100, height: 50)) { |face| face.text("In") }
        end
      end
      ui.event_scope(key: "guard", capture: [:press], on_event: ->(_) { active.value = true if from == CHILD }) do |scope|
        if lazy
          scope.uniform_list(count: 1, height: 120, width: 330, row_height: 110) { |body, _| body.column(&row) }
        else
          scope.column(&row)
        end
      end
    end
    calls
  end

  # allium:GPUI/NativeCard
  def test_changing_callbacks_mid_press_keeps_the_owner
    %i[dropped swapped helper].each do |change|
      assert_equal %i[outer outer_up], changing_events(change, SPACE, CHILD), change
      assert_equal %i[inner], changing_events(change, CHILD, SPACE), change
    end
  end

  # allium:GPUI/NativeCard
  def test_changing_callbacks_in_a_lazy_row_keeps_the_owner
    %i[dropped swapped].each do |change|
      assert_equal %i[outer outer_up], changing_events(change, SPACE, CHILD, lazy: true), change
      assert_equal %i[inner], changing_events(change, CHILD, SPACE, lazy: true), change
    end
  end

  # allium:GPUI/NativeCard
  def test_child_press_does_not_silence_an_unrelated_surface
    calls = []
    trace([[:down, :left, *CHILD], [:up, :left, 230, 160]]) do |ui|
      size = GPUI.style(width: 320, height: 90)
      ui.interactive(on_release: ->(_) { calls << :first }, style: size) do |card|
        card.button("Open", style: GPUI.style(width: 100, height: 50)) {}
      end
      ui.interactive(on_release: ->(_) { calls << :second }, style: size) { |card| card.text("Drop") }
    end
    assert_equal [:second], calls
  end

  # allium:GPUI/NativeCard
  def test_captured_prevent_default_keeps_surface_callbacks
    calls = []
    trace([[:down, :left, *SPACE], [:up, :left, *SPACE]]) do |ui|
      ui.event_scope(key: "guard", capture: [:press], on_event: ->(e) { e.prevent_default }) do |scope|
        scope.interactive(on_press: ->(_) { calls << :press }, on_release: ->(_) { calls << :release },
                          style: GPUI.style(width: 320, height: 90)) { |card| card.text("Card") }
      end
    end
    assert_equal %i[press release], calls
  end

  # allium:GPUI/NativeCard
  def test_press_ownership_survives_a_redraw_that_moves_the_surface
    grown = GPUI.state(false)
    calls = []
    trace([[:down, :left, *SPACE], [:up, :left, *SPACE]]) do |ui|
      ui.text("Shift") if grown.value
      press = ->(_) { calls << :press; grown.value = true }
      ui.interactive(on_press: press, on_release: ->(_) { calls << :release },
                     style: GPUI.style(width: 320, height: grown.value ? 140 : 90)) do |card|
        card.button("Open", style: GPUI.style(width: 100, height: 50)) {}
      end
    end
    assert_equal %i[press release], calls
  end

  # allium:GPUI/NativeCard
  def test_active_color_is_painted_only_while_pressed
    steps = [[:move, :left, 230, 28], [:down, :left, 230, 28], [:up, :left, 230, 28]]
    size = { width: 320, height: 90 }
    wanted = trace(steps.first(1)) { |ui| ui.div(style: GPUI.style(**size, background: "#123456")) {} }
    fill = wanted.first.fetch("fills").last
    seen = trace(steps) { |ui| ui.div(on_click: -> {}, active: "#123456", style: GPUI.style(**size)) {} }
    assert_equal [false, true, false], seen.map { |frame| frame.fetch("fills").include?(fill) }
  end

  # allium:GPUI/NativeCard
  def test_hover_hint_renders_after_delay_and_dismisses
    original = GPUI.method(:native_run)
    scenes = []
    GPUI.define_singleton_method(:native_run) { |frames| scenes.replace(JSON.parse(test_tip_frames(frames))) }
    hint = GPUI.tooltip(description: "Details", delay_ms: 200) { |tip| tip.text("Card details") }
    GPUI.run { |ui| ui.div(tooltip: hint, style: GPUI.style(width: 190, height: 60)) { |card| card.text("Card") } }
    initial, before, shown, hidden = scenes
    assert_equal initial, before
    assert_operator shown, :>, before
    assert_equal initial, hidden
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/NativeCard
  def test_rich_hint_text_keeps_the_default_size
    frames = trace([[:hover, :left, 20, 10], [:hover, :left, 22, 12]]) do |ui|
      hint = GPUI.tooltip(description: "Details", delay_ms: 0) { |tip| tip.text("Tip") }
      ui.div(tooltip: hint, style: GPUI.style(width: 190, height: 60)) { |card| card.text("Card") }
    end
    heights = frames.last.fetch("glyphs").map { |glyph| glyph.fetch("box")[3] }
    assert_equal 7, heights.size
    assert_equal 1, heights.uniq.size, heights.inspect
  end

  # allium:GPUI/NativeCard
  def test_retired_action_and_malformed_rich_hint_wires
    session = GPUI::Session.new { |ui| ui.div(active: "#123456", on_click: -> {}) {} }
    frame = JSON.parse(session.snapshot)
    GPUI.send(:native_validate, JSON.generate(frame))
    [{ "active" => 0x1000000 }, { "tooltip" => " " }, { "tooltip" => { "description" => "X" } },
     { "id" => nil }].each do |bad|
      mutated = JSON.parse(JSON.generate(frame))
      mutated.dig("children", 0).merge!(bad)
      assert_raises(ArgumentError, bad.inspect) { GPUI.send(:native_validate, JSON.generate(mutated)) }
    end
  end
end
