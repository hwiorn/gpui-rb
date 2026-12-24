# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class CalendarTest < Minitest::Test
  # allium:GPUI/Calendar
  def test_gregorian_dates_are_canonical_and_validated
    ["2027-02-29", "1900-02-29", "1500-02-29", "2028-2-09", "2028-01-01 ", "0000-01-01", "10000-01-01"].each do |bad|
      assert_raises(ArgumentError) { GPUI::Calendar.new(bad) }
    end
    assert_raises(TypeError) { GPUI::Calendar.new(20280101) }
    assert_raises(ArgumentError) { GPUI::Calendar.new("2028-02-29", min: "2028-03-01") }
    assert_raises(ArgumentError) { GPUI::Calendar.new("2028-02-29", min: "2028-03-01", max: "2028-01-01") }
    date = +"2000-02-29"
    calendar = GPUI::Calendar.new(date)
    date.clear
    assert_equal "2000-02-29", calendar.value
    assert_predicate calendar.value, :frozen?
    assert_equal "1582-10-10", GPUI::Calendar.new("1582-10-10").value
  end

  # allium:GPUI/Calendar
  def test_navigation_is_bounded_and_independent
    calendar = GPUI::Calendar.new("2027-12-31", min: "2027-12-30", max: "2028-02-29")
    month = GPUI.computed { calendar.month }
    assert_equal "2027-12", month.value
    refute calendar.move(-1)
    assert calendar.move(2)
    assert_equal "2028-02", month.value
    assert_equal "2027-12-31", calendar.value
    refute calendar.move(1)
    assert_raises(TypeError) { calendar.move(1.0) }
    assert_raises(ArgumentError) { calendar.select("2028-03-01") }
    assert calendar.select("2028-02-29")
    refute calendar.select("2028-02-29")
    refute GPUI::Calendar.new("0001-01-01").move(-1)
    refute GPUI::Calendar.new("9999-12-31").move(1)
  end

  # allium:GPUI/Calendar
  def test_disabled_dates_and_single_activation
    dates = []
    calendar = GPUI::Calendar.new("2028-02-28", min: "2028-02-27", max: "2028-03-01")
    driver = GPUI::Testing::Driver.new { |ui| ui.date_picker(calendar) { |day| dates << day } }
    assert driver.text?("February 2028")
    assert_raises(ArgumentError) { driver.press("Previous month") }
    assert_raises(ArgumentError) { driver.press("26") }
    driver.press("29")
    driver.press("29")
    assert_equal ["2028-02-29"], dates
    driver.press("Next month")
    assert driver.text?("March 2028")
    assert_raises(ArgumentError) { driver.press("Next month") }
    assert_raises(ArgumentError) { driver.press("2") }
    driver.press("1")
    assert_equal ["2028-02-29", "2028-03-01"], dates
  ensure
    driver&.close
  end

  # allium:GPUI/Calendar
  def test_stale_grid_and_navigation_ignore_clicks_even_after_return
    calendar = GPUI::Calendar.new("2028-02-28")
    picker = GPUI.build { |ui| ui.date_picker(calendar) { flunk } }.children.first
    buttons = picker.children.flat_map(&:children).grep(GPUI::Button)
    calendar.move(1)
    calendar.move(-1)
    buttons.find { |button| button.label == "29" }.click
    buttons.find { |button| button.label == "Next month" }.click
    assert_equal "2028-02", calendar.month
    assert_equal "2028-02-28", calendar.value
  end

  # allium:GPUI/CalendarApp
  def test_booking_confirmation_is_tied_to_the_chosen_slot
    driver = GPUI::Testing::Driver.load(File.expand_path("../examples/booking.rb", __dir__))
    driver.press("29")
    driver.press("14:00")
    driver.press("Confirm booking")
    assert driver.text?("Confirmed: 2028-02-29 at 14:00")
    driver.press("28")
    refute driver.text?("Confirmed: 2028-02-29 at 14:00")
  ensure
    driver&.close
  end

  # allium:GPUI/Calendar
  def test_day_style_receives_immutable_state_and_cannot_enable_disabled_dates
    calendar = GPUI::Calendar.new("2028-02-28", min: "2028-02-28")
    days = []
    paint = lambda do |day|
      days << day
      GPUI.style(background: "#112233", radius: 0) if day.selected || !day.enabled
    end
    picker = GPUI.build { |ui| ui.date_picker(calendar, day_style: paint) }.children.first
    assert_equal 29, days.length
    assert days.all? { |day| day.frozen? && day.date.frozen? }
    assert_equal ["2028-02-28"], days.select(&:selected).map(&:date)
    assert_equal ["2028-02-28", "2028-02-29"], days.select(&:enabled).map(&:date)
    buttons = picker.children.flat_map(&:children).grep(GPUI::Button)
    disabled = buttons.find { |button| button.label == "27" }
    active = buttons.find { |button| button.label == "28" }
    assert disabled.disabled
    assert_equal 0, active.style.radius
    assert_equal "#112233", active.style.background
    disabled.click
    assert_equal "2028-02-28", calendar.value
    assert_raises(TypeError) { GPUI.build { |ui| ui.date_picker(calendar, day_style: true) } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.date_picker(calendar, day_style: ->(_) { :red }) } }
  end
end
