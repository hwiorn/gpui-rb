# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class CredentialsTest < Minitest::Test
  SITE = "https://example.com"

  def teardown
    @app&.shutdown
    @driver&.close
  end

  # allium:GPUI/StoreCredential
  # allium:GPUI/ReadCredential
  # allium:GPUI/DeleteCredential
  def test_requests_carry_exact_bytes
    commands = lambda do
      GPUI.desktop.store_credential(SITE, "ann", "p\0\xFF".b) {}
      GPUI.desktop.read_credential(SITE) {}
      GPUI.desktop.delete_credential(SITE) {}
      assert_raises(ArgumentError) { GPUI.desktop.store_credential(SITE, "ann", "x") }
      assert_raises(ArgumentError) { GPUI.desktop.read_credential(SITE) }
      assert_raises(ArgumentError) { GPUI.desktop.delete_credential(SITE) }
      assert_raises(ArgumentError) { GPUI.desktop.store_credential("", "ann", "x") {} }
      assert_raises(ArgumentError) { GPUI.desktop.store_credential(SITE, "", "x") {} }
      assert_raises(ArgumentError) { GPUI.desktop.store_credential(SITE, "ann", "") {} }
      assert_raises(ArgumentError) { GPUI.desktop.store_credential(SITE, "ann", "x" * 65_537) {} }
      assert_raises(TypeError) { GPUI.desktop.store_credential(SITE, "ann", nil) {} }
    end
    @app = GPUI::Windows.new
    @app.window(on_open: commands) { |ui| ui.text("x") }
    @app.open(1, 0)
    wires = @app.effects.map { |_, json| JSON.parse(json).except("ticket") }
    assert_equal [
      {"kind" => "store_credential", "url" => SITE, "username" => "ann", "secret" => "7000ff", "replace" => true},
      {"kind" => "read_credential", "url" => SITE},
      {"kind" => "delete_credential", "url" => SITE}
    ], wires
  end

  # allium:GPUI/ReadCredential
  # allium:GPUI/StoreCredential
  # allium:GPUI/DeleteCredential
  def test_credential_replies
    seen = []
    ask = lambda do
      3.times { GPUI.desktop.read_credential(SITE) { |found, error| seen << [found, error] } }
      GPUI.desktop.store_credential(SITE, "ann", "x") { |error| seen << error }
      GPUI.desktop.delete_credential(SITE) { |error| seen << error }
    end
    @driver = GPUI::Testing::Driver.new(on_open: ask) { |ui| ui.text("x") }
    secret = GPUI::Credential.new(username: "ann", secret: "p\0\xFF".b)
    assert_raises(ArgumentError) { @driver.reply(:read_credential, 5) }
    @driver.reply(:read_credential, secret)
    @driver.reply(:read_credential, nil)
    @driver.reply(:read_credential, "denied")
    assert_raises(ArgumentError) { @driver.reply(:store_credential, true) }
    @driver.reply(:store_credential, "locked")
    @driver.reply(:delete_credential, nil)
    assert_equal [[secret, nil], [nil, nil], [nil, "denied"], "locked", nil], seen
    assert_equal Encoding::BINARY, seen.first.first.secret.encoding
  end

  # allium:GPUI/ReadCredential
  def test_unusual_keychain_items_are_answers
    seen = []
    @app = GPUI::Windows.new
    @app.window(on_open: -> { 3.times { GPUI.desktop.read_credential(SITE) { |*answer| seen << answer } } }) { |ui| ui.text("x") }
    @app.open(1, 0)
    tickets = @app.effects.map { |_, json| JSON.parse(json).fetch("ticket") }
    [["", "00"], ["ann", ""], ["ann", "00" * 65_537]].zip(tickets) do |item, ticket|
      @app.reply(1, ticket, JSON.generate([*item, nil]), nil)
    end
    assert_equal [[nil, "stored credential is not supported"]] * 3, seen
  end

  # allium:GPUI/ReadCredential
  def test_errors_of_the_result_block_keep_their_identity
    problem = ArgumentError.new("mine")
    @driver = GPUI::Testing::Driver.new(on_open: -> { GPUI.desktop.read_credential(SITE) { raise problem } }) { |ui| ui.text("x") }
    assert_same problem, assert_raises(ArgumentError) { @driver.reply(:read_credential, nil) }
  end

  # allium:GPUI/SecretPrivacy
  def test_queued_requests_are_not_shown
    require "pp"
    shown = nil
    ask = lambda do
      GPUI.desktop.store_credential(SITE, "ann", "hunter2") {}
      shown = GPUI.desktop.inspect + GPUI.desktop.pretty_inspect
    end
    @driver = GPUI::Testing::Driver.new(on_open: ask) { |ui| ui.text("x") }
    refute_includes shown, "hunter2".unpack1("H*")
    refute_includes shown, "hunter2"
  end

  # allium:GPUI/SecretPrivacy
  def test_secret_is_not_shown
    credential = GPUI::Credential.new(username: "ann", secret: "hunter2")
    require "pp"
    [credential.inspect, credential.to_s, "#{credential}", credential.pretty_inspect, [credential].inspect].each do |text|
      refute_includes text, "hunter2"
      assert_includes text, "ann"
    end
    error = assert_raises(ArgumentError) { GPUI::Credential.new(username: "", secret: "hunter2") }
    refute_includes error.message, "hunter2"
  end
end
