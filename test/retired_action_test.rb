# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class RetiredActionTest < Minitest::Test
  def teardown
    @session&.close
  end

  def test_removed_button_does_not_dispatch_to_a_new_button_or_shortcut
    calls = []
    commands = GPUI::Commands.new.register(:save, shortcut: "cmd-s") { calls << :save }
    mode = :more
    @session = GPUI::Session.new(commands:) do |ui|
      ui.button("More") { calls << :more } if mode == :more
      ui.button("Delete") { calls << :delete } if mode == :delete
    end
    frame = JSON.parse(@session.snapshot)
    more = frame.dig("children", 0, "id")
    mode = :delete
    replacement = JSON.parse(@session.snapshot)
    delete = replacement.dig("children", 0, "id")
    @session.update(more)
    assert_empty calls
    mode = nil
    @session.snapshot
    @session.update(delete)
    assert_empty calls
    @session.update(frame.dig("shortcuts", "cmd-s"))
    assert_equal [:save], calls
  end

  def test_a_rebound_key_with_a_different_handler_does_not_recycle_the_old_event
    hits = []
    destructive = false
    @session = GPUI::Session.new do |ui|
      if destructive
        ui.button("Confirm", focus_key: :selection) { hits << :delete }
      else
        ui.button("Confirm", focus_key: :selection) { hits << :open }
      end
    end
    old = JSON.parse(@session.snapshot).dig("children", 0, "id")
    destructive = true
    current = JSON.parse(@session.snapshot).dig("children", 0, "id")
    @session.update(old)
    assert_empty hits
    @session.update(current)
    assert_equal [:delete], hits
  end

  def test_explicit_button_owners_reject_collisions
    count = 1
    @session = GPUI::Session.new do |ui|
      count.times { ui.button("Pick #{count}", focus_key: :pick) {} }
    end
    @session.snapshot
    count = 2
    assert_raises(ArgumentError) { @session.snapshot }
  end

  def test_retired_accessibility_action_cannot_trigger_an_unrelated_button
    calls = []
    active = true
    @session = GPUI::Session.new do |ui|
      if active
        spin = GPUI::Accessibility.spin_button(value: 0, min: 0,
                                               on_increment: -> { calls << :up },
                                               on_decrement: -> { calls << :down })
        ui.button("Count", a11y: spin) {}
      else
        ui.button("New") { calls << :new }
        ui.button("Delete") { calls << :delete }
      end
    end
    old = JSON.parse(@session.snapshot).dig("children", 0, "a11y", "increment")
    active = false
    @session.snapshot
    @session.update(old)
    assert_empty calls
  end

  def test_retired_link_cannot_trigger_a_new_link_or_command
    calls = []
    label = "Open"
    commands = GPUI::Commands.new.register(:save, shortcut: "cmd-s") { calls << :save }
    @session = GPUI::Session.new(commands:) do |ui|
      ui.interactive_text { |line| line.link(label) { calls << label } } if label
    end
    first = JSON.parse(@session.snapshot).dig("children", 0, "links", 0, "id")
    label = "Delete"
    second = JSON.parse(@session.snapshot).dig("children", 0, "links", 0, "id")
    @session.snapshot(first)
    assert_empty calls
    label = nil
    @session.snapshot
    @session.snapshot(second)
    assert_empty calls
  end
end
