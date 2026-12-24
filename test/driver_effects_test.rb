# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class DriverEffectsTest < Minitest::Test
  def teardown
    @driver&.close
  end

  def test_drag_resolves_current_nodes_and_rebuilds_after_transfer
    received = []
    @driver = GPUI::Testing::Driver.new do |ui|
      ui.column do |list|
        items = received.empty? ? %w[first second] : %w[replacement]
        items.each { |item| list.draggable(item) { |card| card.text(item) } }
      end
      2.times do |lane|
        ui.drop_target(on_drop: ->(payload) { received << "#{lane}:#{payload}" }) {}
      end
      ui.text(received.join(","))
    end
    [-1, 2, "second", 1.0].each do |bad|
      assert_raises(IndexError) { @driver.drag(bad, to: 0) }
      assert_raises(IndexError) { @driver.drag(0, to: bad) }
    end
    assert_same @driver, @driver.drag(1, to: 1)
    assert @driver.text?("1:second")
    assert_raises(IndexError) { @driver.drag(1, to: 0) }
    assert @driver.drag(0, to: 0).text?("1:second,0:replacement")
  end

  def test_ordered_replies_and_nested_requests
    answers = []
    @driver = GPUI::Testing::Driver.new do |ui|
      ui.button("Start") do
        GPUI.desktop.copy("never written")
        GPUI.desktop.prompt("Proceed?", buttons: %w[No Yes]) do |answer|
          answers << answer
          GPUI.desktop.save_path(directory: ".") { |path| answers << path }
        end
        GPUI.desktop.choose_paths(multiple: true) { |paths| answers << paths }
      end
      ui.text(answers.inspect)
    end
    pending = @driver.press("Start").pending_requests
    assert_equal %i[prompt choose_paths], pending
    assert_predicate pending, :frozen?
    assert_raises(ArgumentError) { @driver.reply(:choose_paths, nil) }
    [-1, 2, "Yes", false, 0.0].each { |bad| assert_raises(ArgumentError) { @driver.reply(:prompt, bad) } }
    assert_equal pending, @driver.pending_requests
    assert @driver.reply(:prompt, 1).text?("[1]")
    assert_equal %i[choose_paths save_path], @driver.pending_requests
    ["x", [1], [""], ["bad\0path"]].each { |bad| assert_raises(ArgumentError) { @driver.reply(:choose_paths, bad) } }
    @driver.reply(:choose_paths, ["one", "two"])
    assert_predicate answers.last, :frozen?
    assert answers.last.all?(&:frozen?)
    [42, "", "bad\0path"].each { |bad| assert_raises(ArgumentError) { @driver.reply(:save_path, bad) } }
    assert @driver.reply(:save_path, "draft.json").text?(answers.inspect)
    assert_equal [1, %w[one two], "draft.json"], answers
    assert_empty @driver.pending_requests
    assert_raises(ArgumentError) { @driver.reply(:save_path, nil) }
  end

  def test_cancellation_and_close
    answers = []
    push = ->(value) { answers << value }
    @driver = GPUI::Testing::Driver.new(on_open: lambda {
      GPUI.desktop.choose_paths(&push)
      GPUI.desktop.prompt("Proceed?", &push)
      GPUI.desktop.save_path(directory: ".", &push)
      3.times { GPUI.desktop.paste(&push) }
    }) {}
    assert_raises(ArgumentError) { @driver.reply(:choose_paths, ["a", "b"]) }
    %i[choose_paths prompt save_path paste].each { |kind| @driver.reply(kind, nil) }
    assert_raises(ArgumentError) { @driver.reply(:paste, 5) }
    @driver.reply(:paste, "")
    assert_equal [nil, nil, nil, nil, ""], answers
    assert_equal [:paste], @driver.pending_requests
    @driver.close
    assert_raises(IOError) { @driver.pending_requests }
    assert_raises(IOError) { @driver.reply(:paste, nil) }
    assert_raises(IOError) { @driver.drag(0, to: 0) }
  end

  def test_callback_error_stops_driver
    @driver = GPUI::Testing::Driver.new(on_open: -> { GPUI.desktop.paste { raise "callback failed" } }) {}
    error = assert_raises(RuntimeError) { @driver.reply(:paste, "x") }
    assert_equal "callback failed", error.message
    assert_predicate @driver, :closed?
  end
end
