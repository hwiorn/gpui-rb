# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeWindowDragPlatformTest < Minitest::Test
  # Windows of 200 by 100 pixels at the given screen places; later ones are in front.
  # The first holds a card on the left and a target on the right, the others one target each.
  def drag(*steps, places: [[100, 50], [400, 50]], files: nil)
    @received = []
    @moves = []
    @released = 0
    @asked = []
    @inside = []
    app = GPUI::Windows.new
    target = lambda do |ui, name, **style|
      ui.drop_target(on_drop: ->(item) { @received << [name, item] }, can_drop: ->(_) { @asked << name; true }, on_drag_move: ->(event) { move(name, event) },
                     style: GPUI.style(**style)) { |box| box.text(name.to_s) }
    end
    app.window(size: [200, 100]) do |ui|
      ui.row do |row|
        row.event_scope(key: :around, capture: [:release_out], on_event: ->(_) { @released += 1 }) do |area|
          area.draggable("card", preview: "Card", external_drag_payload: files, style: GPUI.style(width: 100, height: 60)) { |box| box.text("Card") }
        end
        target.call(row, :source, width: 100, height: 80)
      end
    end
    places.drop(1).each_index { |index| app.window(size: [200, 100]) { |ui| target.call(ui, index + 1, width: 150, height: 80) } }
    GPUI.instance_variable_set(:@windows, app)
    @drawn = JSON.parse(GPUI.test_window_drag(app.frames, JSON.generate(places), JSON.generate(steps)))
    raise GPUI.instance_variable_get(:@callback_error) if GPUI.instance_variable_get(:@callback_error)

    @received
  ensure
    app&.shutdown
    GPUI.instance_variable_set(:@windows, nil)
    GPUI.instance_variable_set(:@callback_error, nil)
  end

  # GPUI asks every target on each draw, so count only from the first one that is entered.
  def move(name, event)
    @inside << event.inside? if name == :source
    return unless event.inside?

    @asked.clear if @moves.empty?
    @moves << [name, event.x, event.y]
  end

  PICK = [["down", 20, 20], ["move", 40, 30]].freeze

  # allium:GPUI/WindowDrag
  def test_a_payload_is_dropped_in_another_window
    assert_equal [[1, "card"]], drag(*PICK, ["move", 320, 40], ["move", 330, 50], ["up", 330, 50])
    assert_includes @moves, [1, 30.0, 50.0]
    assert_equal 1, @released, "the source still learns about the release"
  end

  # allium:GPUI/WindowDrag
  def test_the_source_window_repaints_without_the_preview
    # The preview still reaches into the source window when the card is dropped next to it.
    assert_equal [[1, "card"]], drag(*PICK, ["move", 205, 50], ["up", 210, 50], places: [[100, 50], [300, 50]])
    before, after = @drawn.last
    assert_operator @drawn[-2].first.length, :>, after.length, "the preview was visible"
    assert_equal after, before
  end

  # allium:GPUI/WindowDrag
  def test_nothing_is_dropped_between_or_beside_the_target
    assert_empty drag(*PICK, ["move", 320, 40], ["move", 250, 40], ["up", 250, 40])
    assert_empty drag(*PICK, ["move", 480, 95], ["up", 480, 95])
    assert_empty drag(["down", 20, 90], ["move", 40, 90], ["move", 330, 50], ["up", 330, 50]), "nothing was picked up"
  end

  # allium:GPUI/WindowDrag
  def test_a_quick_release_elsewhere_still_drops
    assert_equal [[:source, "card"]], drag(*PICK, ["move", 330, 50], ["up", 150, 40])
    assert_equal [[2, "card"]], drag(*PICK, ["move", 330, 50], ["up", 630, 50], places: [[100, 50], [400, 50], [700, 50]])
  end

  # allium:GPUI/WindowDrag
  def test_a_covered_target_hears_once_that_the_pointer_left
    drag(*PICK, ["move", 120, 40], ["move", 160, 40], ["move", 170, 40], ["up", 170, 40], places: [[100, 50], [250, 50]])
    assert_equal [true, false], @inside.drop_while(&:!)
  end

  # allium:GPUI/WindowDrag
  def test_files_can_still_leave_after_crossing_a_window
    asked = 0
    files = lambda do |_|
      asked += 1
      [GPUI::DragFile.new(path: "/mock/card.txt")]
    end
    crossing = [*PICK, ["move", 160, 40], ["move", 120, 40]]
    overlapping = [[100, 50], [250, 50]]
    # GPUI hands files to the system once, from the window that sees the pointer leave.
    assert_equal [[:source, "card"]], drag(*crossing, ["up", 120, 40], places: overlapping, files:)
    assert_equal 0, asked, "the crossed window must not start it"
    drag(*crossing, ["move", 120, 150], places: overlapping, files:)
    assert_equal 1, asked
  end

  # allium:GPUI/WindowDrag
  def test_another_button_does_not_end_the_drag
    assert_equal [[1, "card"]], drag(*PICK, ["move", 150, 40], ["right", 150, 40], ["up", 150, 40], places: [[100, 50], [200, 50]])
  end

  # allium:GPUI/WindowDrag
  def test_the_front_window_wins
    over = [[100, 50], [200, 50]]
    assert_equal [[1, "card"]], drag(*PICK, ["move", 150, 40], ["up", 150, 40], places: over)
    refute_includes @moves.map(&:first), :source, "a covered target sees no movement"
    assert_equal [1], @asked.uniq, "and is not highlighted"
    behind = [[100, 50], [400, 50], [450, 50]]
    assert_equal [[2, "card"]], drag(*PICK, ["move", 380, 50], ["up", 380, 50], places: behind)
  end
end
