# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class WorkbenchEventsTest < Minitest::Test
  def drive(keys: nil, &render)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) do |frames|
      keys ? test_keys(frames, keys) : test_pointer(frames)
    end
    GPUI.run(&render)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  # allium:GPUI/TypedField allium:GPUI/Form
  def test_validation_redraw_preserves_focus_and_submit
    form = GPUI::Form.new(name: "지민", team: "Ink")
    form[:name].required
    accepted = []
    attempts = []
    drive(keys: %w[tab ctrl-a backspace tab enter shift-tab ctrl-z tab enter]) do |ui|
      ui.field("Name", form[:name])
      ui.field("Team", form[:team], on_submit: lambda { |_|
        attempts << form.submit { |values| accepted << values }
      })
    end
    assert_equal [false, true], attempts
    assert_equal [{ name: "지민", team: "Ink" }], accepted
    refute form.dirty?
  end

  # allium:GPUI/Workbench allium:GPUI/History
  def test_drag_between_scrolling_lanes_commits_once
    changes = GPUI::History.new("Ready")
    received = []
    style = GPUI.style(width: 100, height: 90)
    drive do |ui|
      ui.row(gap: 0) do |row|
        %w[Ready Doing].each do |lane|
          row.drop_target(style:, on_drop: lambda { |id|
            received << [id, lane]
            changes.commit(lane)
          }) do |target|
            target.scroll(height: 86, width: 100) do |list|
              next unless changes.value == lane

              list.draggable("task-7", style:) do |card|
                card.text("Task")
                card.button("Edit") { flunk "drag activated button" }
              end
            end
          end
        end
      end
    end
    assert_equal [["task-7", "Doing"]], received
    assert_equal "Doing", changes.value
    assert changes.undo
    assert_equal "Ready", changes.value
  end
end
