# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class AwesomePortsTest < Minitest::Test
  def start_sample(name)
    @driver = GPUI::Testing::Driver.load(File.expand_path("../examples/awesome_gpui/#{name}.rb", __dir__))
  end

  def teardown
    @driver&.close
  end

  def test_fxcalc_changes_base_and_recomputes_board
    app = start_sample("fxcalc")
    app.press("Clear").press("2").press("0")
    assert app.text?("EUR 16.00")
    assert app.press("Use EUR").text?("USD 25.00")
    assert app.fill("Filter currencies", "yen").text?("JPY 3750.00")
    refute app.text?("USD 25.00")
    assert app.fill("Amount", "1e").text?("Enter a positive amount.")
    assert app.fill("Amount", "8").text?("JPY 1500.00")
  end

  def test_tallypad_recomputes_dependencies_and_recovers_per_line
    app = start_sample("tallypad")
    app.fill("Expressions", "cost = 3 * 40\ncost * 15%\n1 / 0\nexit()\ncost + 1")
    assert app.text?("2: 18")
    assert app.text?("3: Division by zero")
    assert app.text?("4: Invalid expression")
    assert app.text?("5: 121")
    assert app.fill("Expressions", "cost = 250\ncost * 15%").text?("2: 37.5")
    large = "1" + "0" * 308
    assert app.fill("Expressions", "#{large}\n#{large}").text?("Total: Out of range")
    assert app.press("Clear").text?("Total: 0")
  end

  def test_flowlist_capture_filter_complete_reopen
    app = start_sample("flowlist")
    app.fill("Capture task", "Read guide #docs due:today").submit("Capture task")
    app.press("Today").fill("Search tasks", "#docs")
    assert app.text?("Read guide")
    app.press("Complete")
    refute app.text?("Read guide")
    assert app.press("Completed").text?("Read guide")
    app.press("Reopen").press("Inbox")
    assert app.text?("Read guide")
    assert app.fill("Capture task", "#docs").press("Add").text?("Enter a task title.")
  end

  def test_reader_cycles_matches_and_splits_notes
    app = start_sample("markdown_viewer")
    app.fill("Find in note", "trail")
    assert app.text?("Match 1 of 2")
    assert app.press("Next").text?("Match 2 of 2")
    assert app.press("Next").text?("Match 1 of 2")
    assert app.press("Split").text?("Packing list")
    assert app.press("Single").press("Packing.md").text?("No matches")
    assert app.fill("Find in note", "water").text?("Match 1 of 1")
  end
end
