# frozen_string_literal: true

require "gpui/testing"
require "minitest/autorun"

class DynamicWindowsTest < Minitest::Test
  def setup
    @app = GPUI::Windows.new(app_id: "org.example.Windows")
  end

  def teardown
    @app.shutdown
  end

  def test_callbacks_append_ordered_independent_windows_without_reusing_slots
    calls = []
    @app.window(title: "Main") do |ui|
      ui.button("Open") do
        n = calls.length
        @app.window(title: "Child #{n}", on_open: -> { calls << [:open, n] }) do |child|
          child.button("Record") { calls << [:record, n] }
        end
      end
    end
    @app.window(title: "Other") { |ui| ui.text("Second") }
    @app.frames
    @app.open(42, 0)
    @app.fetch(42).update(0)
    assert @app.busy?
    index, snapshot = @app.take_openings.fetch(0)
    assert_equal 2, index
    assert_equal "Child 0", JSON.parse(snapshot).dig("window", "title")
    assert_equal "org.example.Windows", JSON.parse(snapshot).dig("window", "identity", "identifier")
    assert_empty @app.take_openings
    @app.open(93, index)
    @app.open(75, 1)
    @app.fetch(93).update(0)
    @app.close(93)
    @app.fetch(42).update(0)
    following, = @app.take_openings.fetch(0)
    assert_equal 3, following
    @app.open(94, following)
    assert_equal [[:open, 0], [:record, 0], [:open, 2]], calls
  end

  def test_reject_non_callbacks_and_mismatched_app_or_menus
    changes = {}
    @app.window { |ui| ui.button("Open") { @app.window(**changes) { |box| box.text("Child") } } }
    @app.frames
    @app.open(1, 0)
    assert_raises(RuntimeError) { @app.window {} }
    changes[:app_id] = "org.example.Other"
    assert_raises(ArgumentError) { @app.fetch(1).update(0) }
    changes.clear
    commands = GPUI::Commands.new.register(:other, shortcut: "cmd-o") {}
    commands.menu("Actions") { |menu| menu.item("Other", :other) }
    changes[:commands] = commands
    assert_raises(ArgumentError) { @app.fetch(1).update(0) }
    assert_empty @app.take_openings
  end

  def test_demo_opens_only_requested_kinds
    windows = GPUI::Testing::Driver.load_windows(File.expand_path("../examples/gpui/window.rb", __dir__))
    assert_equal 1, windows.size
    main = windows.first
    main.press("Open popup").press("Open dialog")
    assert_equal 3, windows.size
    assert_equal %w[popup dialog], windows.drop(1).map { |child| JSON.parse(child.snapshot).dig("window", "features", "kind") }
    windows.last.press("Confirm")
    assert main.refresh.text?("Dialog confirmed")
  ensure
    windows&.each(&:close)
  end
end
