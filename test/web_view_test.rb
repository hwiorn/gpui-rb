# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"
require "tempfile"

class WebViewTest < Minitest::Test
  def driver(source)
    file = Tempfile.new(["web", ".rb"])
    file.write(source)
    file.close
    @driver = GPUI::Testing::Driver.load(file.path)
  end

  def teardown
    @driver&.close
  end

  def node(data = @driver.snapshot)
    data = JSON.parse(data) if data.is_a?(String)
    return data if data.is_a?(Hash) && data["kind"] == "web_view"

    values = data.is_a?(Hash) ? data.values : Array(data)
    values.grep(Enumerable).each { |value| found = node(value) and return found }
    nil
  end

  # allium:GPUI/WebPage
  def test_load_sends_a_new_request_only_when_asked
    driver(<<~RUBY)
      web = GPUI::WebView.new("https://example.com/")
      count = GPUI.state(0)
      GPUI.run do |ui|
        ui.text("Count \#{count.value}")
        ui.button("Count") { count.value += 1 }
        ui.button("Load") { web.load("http://localhost:1234/a?b=c") }
        ui.button("HTML") { web.load_html("<p>한글</p>", base_url: "https://example.com/") }
        ui.web_view(web, width: 300)
      end
    RUBY
    first = node
    assert_equal({ "revision" => 1, "url" => "https://example.com/" }, first["source"])
    assert_equal 300, first["width"]
    refute first.key?("height")
    @driver.press("Count")
    assert_equal first, node
    @driver.press("Load")
    assert_equal({ "revision" => 2, "url" => "http://localhost:1234/a?b=c" }, node["source"])
    @driver.press("HTML")
    assert_equal({ "revision" => 3, "html" => "<p>한글</p>", "base_url" => "https://example.com/" }, node["source"])
    assert_equal first["id"], node["id"]
  end

  # A command after load must act on the new page, even before the next frame or while hidden.
  def test_load_in_a_callback_is_sent_before_later_commands
    web = GPUI::WebView.new("https://example.com/")
    session = GPUI::Session.new do |ui|
      ui.button("Go") { web.load("https://example.com/b"); web.stop }
    end
    id = JSON.parse(session.snapshot).fetch("children").fetch(0).fetch("id")
    session.update(id)
    sent = session.drain_effects.map { |wire| JSON.parse(wire) }
    assert_equal %w[web_load web_action], sent.map { |command| command["kind"] }
    assert_equal({ "revision" => 2, "url" => "https://example.com/b" }, sent[0]["source"])
  ensure
    session&.close
  end

  def test_another_window_can_load_without_taking_the_page
    web = GPUI::WebView.new
    bar = GPUI::Session.new { |ui| ui.button("Go") { web.load("https://example.com/") } }
    page = GPUI::Session.new { |ui| ui.web_view(web) }
    go = -> { bar.update(JSON.parse(bar.snapshot).fetch("children").fetch(0).fetch("id")) }
    go.call
    assert_equal 1, node(page.snapshot)["source"]["revision"]
    go.call
    assert_equal 2, node(page.snapshot)["source"]["revision"]
    assert_empty bar.drain_effects
  ensure
    bar&.close
    page&.close
  end

  def test_cookies_can_be_stored_before_the_first_address_loads
    web = GPUI::WebView.new("https://example.com/")
    session = GPUI::Session.new(on_open: lambda {
      web.set_cookie(GPUI::WebCookie.new(name: "a", value: "b", domain: "example.com"))
      web.evaluate("1")
    }) { |ui| ui.text("Later") }
    session.start
    assert_equal %w[web_set_cookie web_load web_script], session.drain_effects.map { |wire| JSON.parse(wire)["kind"] }
  ensure
    session&.close
  end

  def test_commands_do_not_bring_back_a_closed_page
    web = GPUI::WebView.new("https://example.com/")
    session = GPUI::Session.new(on_open: -> { web.close; web.stop; web.back }) { |ui| ui.text("Closed") }
    session.start
    assert_equal %w[web_action] * 3, session.drain_effects.map { |wire| JSON.parse(wire)["kind"] }
  ensure
    session&.close
  end

  # allium:GPUI/WebStatus
  def test_progress_redraws_only_where_it_is_read
    { "title" => false, "progress" => true }.each do |field, redraw|
      web = GPUI::WebView.new("https://example.com/")
      session = GPUI::Session.new { |ui| ui.text(web.public_send(field).to_s); ui.web_view(web) }
      session.start
      session.snapshot
      session.web_event(web.id, "status", JSON.generate(progress: 0.5))
      assert_equal redraw, session.busy?, field
    ensure
      session&.close
    end
  end

  def test_rejects_other_schemes_and_bad_options
    ["file:///etc/passwd", "javascript:alert(1)", "example.com", "https://", "https://a b", "https://a\0", ""].each do |url|
      assert_raises(ArgumentError, url) { GPUI::WebView.new(url) }
    end
    assert_raises(TypeError) { GPUI::WebView.new(:home) }
    assert_raises(ArgumentError) { GPUI::WebView.new(profile: "") }
    assert_raises(TypeError) { GPUI::WebView.new(on_navigate: true) }
    web = GPUI::WebView.new
    assert_raises(ArgumentError) { web.load_html("x" * (GPUI::WebView::MAX_HTML + 1)) }
    assert_raises(ArgumentError) { web.load_html("x", base_url: "file:///") }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.web_view(web, width: 0) } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.web_view("https://example.com") } }
  end

  # allium:GPUI/WebProfile
  def test_profiles_are_stable_and_distinct
    ids = %w[com.example.one com.example.one com.example.two].map do |profile|
      GPUI::Session.new { |ui| ui.web_view(GPUI::WebView.new(profile:)) }.snapshot.then { |json| node(json)["config"]["profile"] }
    end
    assert_match(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/, ids[0])
    assert_equal ids[0], ids[1]
    refute_equal ids[0], ids[2]
    refute node(GPUI::Session.new { |ui| ui.web_view(GPUI::WebView.new) }.snapshot)["config"].key?("profile")
  end

  # allium:GPUI/WebStatus
  # allium:GPUI/WebNavigation
  def test_status_navigation_load_and_messages_reach_the_window
    driver(<<~RUBY)
      log = GPUI.state("")
      web = GPUI::WebView.new("https://example.com/",
        on_navigate: ->(url) { log.value = url; !url.include?("blocked") },
        on_load: -> { log.value = "loaded" },
        on_message: ->(value) { log.value = value.inspect })
      GPUI.run do |ui|
        ui.text("\#{web.title}|\#{web.url}|\#{web.loading?}|\#{web.progress}|\#{web.can_go_back?}|\#{web.can_go_forward?}|\#{web.error}")
        ui.text(log.value)
        ui.web_view(web)
      end
    RUBY
    assert_equal true, node["config"]["policy"]
    assert_equal true, node["config"]["messages"]
    @driver.web_event(:status, { url: "https://example.com/x", title: "X", loading: true, progress: 0.5, back: true, forward: false, error: nil })
    assert_includes @driver.texts, "X|https://example.com/x|true|0.5|true|false|"
    assert_equal false, @driver.web_navigate("https://blocked.example/")
    assert_includes @driver.texts, "https://blocked.example/"
    assert_equal true, @driver.web_navigate("https://example.com/y")
    @driver.web_event(:load)
    assert_includes @driver.texts, "loaded"
    @driver.web_event(:message, { "a" => [1, nil] })
    assert_includes @driver.texts, { "a" => [1, nil] }.inspect
  end

  # allium:GPUI/WebCookies
  # allium:GPUI/WebScript
  def test_cookies_and_scripts_reply_to_the_callback
    driver(<<~RUBY)
      log = GPUI.state("")
      web = GPUI::WebView.new("https://app.example.com/")
      sid = GPUI::WebCookie.new(name: "sid", value: "secret", domain: "app.example.com", http_only: true)
      GPUI.run do |ui|
        ui.text(log.value)
        ui.button("Read") { web.cookies("https://app.example.com/a") { |list, error| log.value = error || list.map(&:name).join(",") } }
        ui.button("All") { web.cookies { |list, error| log.value = error || list.map(&:name).join(",") } }
        ui.button("Set") { web.set_cookie(sid) { |error| log.value = error || "stored" } }
        ui.button("Delete") { web.delete_cookie(sid) { |error| log.value = error || "deleted" } }
        ui.button("Clear") { web.clear_data { |error| log.value = error || "cleared" } }
        ui.button("Script") { web.evaluate("1 + 1") { |value, error| log.value = error || value.to_s } }
        ui.button("Back") { web.back }
        ui.web_view(web)
      end
    RUBY
    cookie = ->(name, **rest) { GPUI::WebCookie.new(name:, value: "v", domain: "app.example.com", **rest) }
    jar = [cookie.("host"), cookie.("parent", domain: ".example.com"), cookie.("other", domain: ".other.com"),
           cookie.("sub", domain: "x.app.example.com"), cookie.("deep", path: "/ab"), cookie.("path", path: "/a")]
    @driver.press("Read").reply(:web_cookies, jar)
    assert_includes @driver.texts, "host,parent,path"
    @driver.press("All").reply(:web_cookies, jar)
    assert_includes @driver.texts, "host,parent,other,sub,deep,path"
    @driver.press("Read").reply(:web_cookies, "web views need macOS")
    assert_includes @driver.texts, "web views need macOS"
    { "Set" => [:web_set_cookie, "stored"], "Delete" => [:web_delete_cookie, "deleted"], "Clear" => [:web_clear_data, "cleared"] }.each do |label, (kind, text)|
      @driver.press(label).reply(kind, nil)
      assert_includes @driver.texts, text
      @driver.press(label).reply(kind, "failed #{kind}")
      assert_includes @driver.texts, "failed #{kind}"
    end
    @driver.press("Script").reply(:web_script, [2, nil])
    assert_includes @driver.texts, "2"
    @driver.press("Script").reply(:web_script, [nil, "ReferenceError"])
    assert_includes @driver.texts, "ReferenceError"
    @driver.press("Back")
    assert_empty @driver.pending_requests
  end

  def test_cookie_values_are_hidden_and_checked
    cookie = GPUI::WebCookie.new(name: "sid", value: "secret", domain: "example.com", expires: Time.at(2_000_000_000), same_site: :lax)
    refute_includes cookie.inspect, "secret"
    refute_includes cookie.to_s, "secret"
    assert_equal "/", cookie.path
    [{ name: "" }, { name: "a=b" }, { value: "a;b" }, { value: "a\nb" }, { domain: "" }, { path: "a" }, { same_site: :all }].each do |bad|
      assert_raises(ArgumentError, bad.inspect) { GPUI::WebCookie.new(name: "a", value: "b", domain: "c.com", **bad) }
    end
    assert_raises(TypeError) { GPUI::WebCookie.new(name: "a", value: "b", domain: "c.com", expires: 12) }
  end

  def test_commands_need_the_owning_window
    web = GPUI::WebView.new("https://example.com/")
    assert_raises(RuntimeError) { web.back }
    assert_raises(RuntimeError) { web.evaluate("1") { nil } }
    session = GPUI::Session.new { |ui| ui.web_view(web) }
    session.snapshot
    assert_raises(ArgumentError) { GPUI::Session.new { |ui| ui.web_view(web) }.snapshot }
    session.close
    GPUI::Session.new { |ui| ui.web_view(web) }.snapshot
  end
end
