# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class DeskToolsTest < Minitest::Test
  def example(name)
    @app = GPUI::Testing::Driver.load(File.expand_path("../examples/#{name}.rb", __dir__))
  end

  def teardown
    @app&.close
  end

  # allium:GPUI/Calendar allium:GPUI/CalendarApp
  def test_boundaries_and_confirmation_in_a_small_app
    app = example("booking")
    assert_raises(ArgumentError) { app.press("Previous month") }
    assert app.press("29").press("14:00").press("Confirm booking").text?("Confirmed: 2028-02-29 at 14:00")
    assert_raises(ArgumentError) { app.press("Confirm booking") }
    assert app.press("Next month").press("31").text?("Selected: 2028-03-31 at 14:00")
  end

  # allium:GPUI/GridBatch allium:GPUI/InventoryChanges
  def test_sorted_filtered_stock_changes_and_explicit_removal
    app = example("inventory")
    app.press("Stock").fill("Find SKU, product or bin", "No such product")
    assert app.text?("No matches")
    app.press("New product").fill("Product name", "낮은 선반").press("Add product")
    assert app.text?("INV-100001")
    app.press("Edit stock").fill("0 to 99999", "8").press("Save stock")
    assert app.text?("In stock: 8")
    app.press("Reset").fill("Find SKU, product or bin", "낮은 선반")
    assert app.text?("1 of 100001 records")
    assert app.press("Delete").press("Cancel").text?("In stock: 8")
    assert app.press("Delete").press("Confirm delete").text?("0 of 100000 records")
  end

  # allium:GPUI/ChartViewport allium:GPUI/ChartApp allium:GPUI/SurfaceDriver
  def test_market_history_is_independent_of_the_trade_price_and_live_clock
    app = example("market")
    assert app.text?("Live · 60 bars")
    assert app.pointer(:wheel, x: 170, y: 80, delta_y: 1).text?("Live · 30 bars")
    assert app.key(:key_down, "left").text?("History · 30 bars")
    assert_includes app.texts.join(" "), "T-35"
    app.press("Step")
    assert_includes app.texts.join(" "), "T-35"
    app.press("Buy")
    assert_includes app.texts.join(" "), "T1     SIM00000     BUY 10"
    assert app.key(:key_down, "end").text?("Live · 30 bars")
    assert_includes app.texts.join(" "), "T-28"
    assert app.text?("Position 10")
  end

  # allium:GPUI/EditorJourney allium:GPUI/StudioJourney
  def test_unicode_document_jump_preserves_history_and_search
    app = example("studio")
    app.fill("Document text", "밤👩‍💻밤\n달").fill("Find", "밤").press("Previous")
    assert app.text?("Match at character 3")
    assert app.fill("Line:Column", "1:5").press("Go").text?("Invalid line or column")
    assert app.fill("Line:Column", "2:2").press("Go").text?("Line 2, column 2")
    assert app.press("Undo").press("Redo").text?("밤👩‍💻밤\n달")
  end

  # allium:GPUI/ChartApp
  def test_oldest_multi_minute_bar_and_cursor_stay_put_when_zooming_out
    app = example("market")
    app.press("15m").key(:key_down, "home")
    selected = -> { app.texts.find { |s| s.include?("    Vol ") } }
    times = -> { app.texts.grep(/\AT-?\d+\z/) }
    old = selected.call
    first = times.call.first
    refute_nil old
    refute_nil first
    app.press("-")
    assert_equal first, times.call.first
    assert_equal old, selected.call
    app.press("Step")
    assert_equal old, selected.call
    assert app.press("Live").text?("T1")
  end

  # allium:GPUI/CanvasLabel
  def test_drawing_labels_and_readout_share_selection
    app = example("labels")
    assert app.text?("Design · 12 hours")
    assert app.pointer(:move, x: 30, y: 52).text?("Build · 24 hours")
    assert app.key(:key_down, "down").text?("Test · 8 hours")
    assert app.key(:key_down, "home").text?("Design · 12 hours")
    surface = JSON.parse(app.snapshot).fetch("children").find { |node| node["kind"] == "interactive" }
    canvas = surface.fetch("child").fetch("children").first
    labels = canvas.fetch("shapes").filter_map { |shape| shape["content"] if shape["kind"] == "text" }
    assert_equal %w[Design 12 Build 24 Test 8], labels
  end
end
