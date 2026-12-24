# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class OpenUrlsTest < Minitest::Test
  def teardown
    @app&.shutdown
    @driver&.close
  end

  # allium:GPUI/OpenUrls
  def test_first_open_handler_receives_urls_once
    seen = []
    @app = GPUI::Windows.new
    @app.window { |ui| ui.text("plain") }
    2.times { |i| @app.window(on_open_urls: ->(urls) { seen << [i, urls] }) { |ui| ui.text(seen.length.to_s) } }
    @app.frames
    refute @app.open_urls(["app://early/1"])
    refute @app.open_urls(["app://early/2"])
    @app.open(1, 0)
    assert_empty seen
    @app.open(2, 1)
    @app.open(3, 2)
    assert_equal [[0, ["app://early/1", "app://early/2"]]], seen
    assert_predicate seen.first.last, :frozen?
    assert seen.first.last.all?(&:frozen?)
    assert @app.open_urls(["app://late"])
    @app.close(2)
    assert @app.open_urls(["app://next"])
    assert_equal [[0, ["app://late"]], [1, ["app://next"]]], seen.drop(1)
  end

  # allium:GPUI/OpenUrls
  def test_urls_wait_for_a_window_that_is_declared_later
    @app = GPUI::Windows.new
    @app.window { |ui| ui.text("x") }
    @app.frames
    300.times { |i| refute @app.open_urls(["app://#{i}"]) }
    @app.open(1, 0)
    late = []
    @app.fetch(1).send(:in_window) { @app.window(on_open_urls: ->(urls) { late.concat(urls) }) { |ui| ui.text("y") } }
    @app.take_openings
    @app.open(2, 1)
    assert_equal Array.new(256) { |i| "app://#{i}" }, late
    assert_raises(TypeError) { GPUI::Session.new(on_open_urls: true) {} }
  end

  # allium:GPUI/OpenUrls
  def test_a_window_closed_by_on_open_leaves_urls_for_the_next
    seen = []
    @app = GPUI::Windows.new
    @app.window(on_open: -> { GPUI.desktop.close }, on_open_urls: ->(_) { flunk "closed" }) { |ui| ui.text("x") }
    @app.window(on_open_urls: ->(urls) { seen.concat(urls) }) { |ui| ui.text("y") }
    @app.frames
    @app.open_urls(["app://kept"])
    @app.open(1, 0)
    @app.open(2, 1)
    assert_equal ["app://kept"], seen
  end

  # allium:GPUI/OpenUrls
  def test_a_failed_launch_url_closes_its_session
    problem = IOError.new("bad url")
    session = nil
    value = GPUI.state(0)
    @app = GPUI::Windows.new
    @app.window(on_open_urls: ->(_) { raise problem }) { |ui| ui.text(value.value.to_s) }
    @app.frames
    @app.open_urls(["app://bad"])
    session = @app.instance_variable_get(:@pending).fetch(0)
    assert_same problem, assert_raises(IOError) { @app.open(1, 0) }
    refute session.instance_variable_get(:@active)
    assert_empty session.instance_variable_get(:@subscriptions)
    assert_raises(KeyError) { @app.fetch(1) }
  end

  # allium:GPUI/OpenUrls
  def test_driver_delivers_urls
    last = GPUI.state("none")
    @driver = GPUI::Testing::Driver.new(on_open_urls: ->(urls) { last.value = urls.first }) { |ui| ui.text(last.value) }
    assert @driver.open_urls(["app://x"]).text?("app://x")
    [[], "app://x", [1]].each { |bad| assert_raises(ArgumentError) { @driver.open_urls(bad) } }
  end

  # allium:GPUI/UrlScheme
  def test_scheme_registration
    seen = []
    ask = lambda do
      2.times { GPUI.desktop.register_url_scheme("my-app+1.0") { |error| seen << error } }
      ["", "1app", "a b", "app://", "app:"].each do |bad|
        assert_raises(ArgumentError) { GPUI.desktop.register_url_scheme(bad) { flunk } }
      end
      assert_raises(ArgumentError) { GPUI.desktop.register_url_scheme("app") }
    end
    @driver = GPUI::Testing::Driver.new(on_open: ask) { |ui| ui.text("x") }
    assert_raises(ArgumentError) { @driver.reply(:register_url_scheme, true) }
    @driver.reply(:register_url_scheme, nil)
    @driver.reply(:register_url_scheme, "not bundled")
    assert_equal [nil, "not bundled"], seen
  end

  # allium:GPUI/Reopen
  def test_driver_reports_reopen
    seen = []
    @driver = GPUI::Testing::Driver.new(on_system_event: ->(event) { seen << event }) { |ui| ui.text("x") }
    @driver.system_event(:reopen)
    assert_equal [:reopen], seen
  end
end
