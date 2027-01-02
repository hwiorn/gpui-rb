# frozen_string_literal: true

require "digest"
require "uri"

module GPUI
  WebCookie = Data.define(:name, :value, :domain, :path, :expires, :secure, :http_only, :same_site) do
    def initialize(name:, value:, domain:, path: "/", expires: nil, secure: false, http_only: false, same_site: nil)
      raise TypeError, "expected cookie Strings" unless [name, value, domain, path].all?(String)
      raise TypeError, "expected a Time" unless expires.nil? || expires.is_a?(Time)
      raise TypeError, "expected true or false" unless [secure, http_only].all? { |flag| [true, false].include?(flag) }
      raise ArgumentError, "same_site must be :lax, :strict or nil" unless [nil, :lax, :strict].include?(same_site)

      name, value, domain, path = [name, value, domain, path].map { |text| text.encode(Encoding::UTF_8).freeze }
      unless [name, value, domain, path].all? { |text| text.valid_encoding? && !text.match?(/[\x00-\x1f\x7f;]/) }
        raise ArgumentError, "cookies cannot hold control characters or semicolons"
      end
      raise ArgumentError, "invalid cookie name" if name.empty? || name.match?(/[=\s]/)
      raise ArgumentError, "invalid cookie domain" if domain.empty? || domain.match?(%r{[\s/]})
      raise ArgumentError, "cookie path must start with /" unless path.start_with?("/")

      super
    end

    # Whether a request to this address would carry the cookie.
    def sent_to?(url)
      uri = WebView.address(url)
      host = uri.host.downcase
      owner = domain.downcase
      named = owner.start_with?(".") ? ".#{host}".end_with?(owner) : host == owner
      place = uri.path.empty? ? "/" : uri.path
      inside = place == path || place.start_with?(path.end_with?("/") ? path : "#{path}/")
      named && inside && (!secure || uri.scheme == "https")
    end

    # Logs and error reports print objects, and a cookie can be a login.
    def inspect
      "#<GPUI::WebCookie name=#{name.inspect} value=[hidden] domain=#{domain.inspect} path=#{path.inspect}>"
    end
    alias_method :to_s, :inspect

    def pretty_print(printer)
      printer.text(inspect)
    end
  end

  WebPage = Data.define(:view, :width, :height)

  # A web page that outlives the frames showing it. It belongs to the first window that
  # shows or commands it, until that window closes.
  class WebView
    MAX_HTML = 1_048_576
    MAX_SCRIPT = 1_048_576
    BLANK = { url: nil, title: "", loading: false, progress: 0.0, back: false, forward: false, error: nil }.freeze
    private_constant :BLANK

    @last_id = 0
    class << self
      def address(url)
        raise TypeError, "expected a String address" unless url.is_a?(String)

        uri = URI.parse(url)
        return uri if uri.is_a?(URI::HTTP) && !uri.host.to_s.empty?

        raise ArgumentError, "expected an http or https address"
      rescue URI::InvalidURIError
        raise ArgumentError, "expected an http or https address"
      end

      private def next_id = @last_id += 1
    end

    attr_reader :id

    def initialize(url = nil, profile: nil, on_navigate: nil, on_load: nil, on_message: nil)
      unless [on_navigate, on_load, on_message].all? { |callback| callback.nil? || callback.is_a?(Proc) }
        raise TypeError, "expected a callback proc"
      end
      raise TypeError, "expected a String profile" unless profile.nil? || profile.is_a?(String)
      raise ArgumentError, "profile must not be empty" if profile&.empty?

      @id = WebView.send(:next_id)
      @on_navigate = on_navigate
      @on_load = on_load
      @on_message = on_message
      @config = { policy: !on_navigate.nil?, messages: !on_message.nil? }
      @config[:profile] = store_id(profile) if profile
      @config.freeze
      @source = State.new({})
      @status = blank
      return if url.nil?

      WebView.address(url)
      request(url: url.dup)
    end

    def load(url)
      WebView.address(url)
      open(url: url.dup)
    end

    def load_html(html, base_url: nil)
      raise TypeError, "expected String HTML" unless html.is_a?(String)
      raise ArgumentError, "HTML exceeds #{MAX_HTML} bytes" if html.bytesize > MAX_HTML

      html = html.encode(Encoding::UTF_8)
      raise ArgumentError, "expected UTF-8 HTML without NUL" unless html.valid_encoding? && !html.include?("\0")

      WebView.address(base_url) if base_url
      open(**{ html:, base_url: }.compact)
    end

    def url = status(:url)
    def title = status(:title)
    def error = status(:error)
    def progress = status(:progress)
    def loading? = status(:loading)
    def can_go_back? = status(:back)
    def can_go_forward? = status(:forward)

    def back = act(:back)
    def forward = act(:forward)
    def reload = act(:reload)
    def stop = act(:stop)

    # Free the page. Showing the web view again starts from its last requested source.
    def close
      desk.send(:enqueue, :web_action, page: @id, action: :close)
      # Nothing is pending, so later commands leave the page closed.
      @sent = @source.value[:revision]
      nil
    end

    def evaluate(script, &done)
      raise TypeError, "expected a String script" unless script.is_a?(String)
      raise ArgumentError, "script exceeds #{MAX_SCRIPT} bytes" if script.bytesize > MAX_SCRIPT

      done ||= ->(_value, _error) {}
      send_source
      ask(:web_script, ->((value, error)) { done.call(value, error) }, script: desk.send(:string, script))
    end

    # Without an address, every cookie of this page's profile.
    def cookies(url = nil, &done)
      raise ArgumentError, "missing result block" unless done
      WebView.address(url) if url

      ask(:web_cookies, lambda { |(list, error)|
        next done.call([].freeze, error) if error

        found = list.filter_map { |fields| received(fields) }
        found.select! { |cookie| cookie.sent_to?(url) } if url
        done.call(found.freeze, nil)
      })
    end

    def set_cookie(cookie, &done) = change_cookie(:web_set_cookie, cookie, done)
    def delete_cookie(cookie, &done) = change_cookie(:web_delete_cookie, cookie, done)

    # Remove the cookies, storage and caches of this page's profile.
    def clear_data(&done)
      ask(:web_clear_data, done || ->(_error) {})
    end

    def inspect = "#<GPUI::WebView id=#{@id}>"

    private

    # One state for each field, so a label with the title ignores progress.
    def blank = BLANK.transform_values { |value| State.new([value]) }

    def status(field) = @status.fetch(field).value.first

    # The owning window sends the request at once, so it stays in order with other commands
    # and reaches a hidden page. Elsewhere it waits for that window's next frame or command.
    def open(**source)
      request(**source)
      send_source if @desktop && @desktop.equal?(Thread.current[:gpui_desktop])
      nil
    end

    def send_source
      source = @source.value
      return if source.empty? || source[:revision] == @sent

      desk.send(:enqueue, :web_load, page: @id, config: @config, source:)
      @sent = source[:revision]
    end

    def request(**source)
      @source.value = source.merge(revision: @source.value.fetch(:revision, 0) + 1)
      nil
    end

    def store_id(profile)
      hex = Digest::SHA256.hexdigest("gpui-web-profile\0#{profile.encode(Encoding::UTF_8)}")
      # RFC 9562 version 8: an identifier derived by the application.
      hex[12] = "8"
      hex[16] = "a"
      [hex[0, 8], hex[8, 4], hex[12, 4], hex[16, 4], hex[20, 12]].join("-").freeze
    end

    def desk
      GPUI.desktop.tap { |desktop| claim(desktop) }
    end

    def claim(desktop)
      if @desktop && !@desktop.equal?(desktop) && !@desktop.closed?
        raise ArgumentError, "a web view belongs to one window"
      end

      @desktop = desktop
      desktop.web_views[@id] = self
    end

    # The window closed and took the page with it.
    def release
      @desktop = nil
      @sent = nil
      @status = blank
    end

    def act(action)
      send_source
      desk.send(:enqueue, :web_action, page: @id, action:)
    end

    def ask(kind, done, **payload)
      desk.send(:request, kind, done, page: @id, config: @config, **payload)
    end

    def change_cookie(kind, cookie, done)
      raise TypeError, "expected a WebCookie" unless cookie.is_a?(WebCookie)

      ask(kind, done || ->(_error) {}, cookie: cookie.to_h.merge(expires: cookie.expires&.to_f))
    end

    # Servers can store cookies this class would refuse to create, so leave those out.
    def received(fields)
      fields = fields.transform_keys(&:to_sym)
      WebCookie.new(**fields, expires: fields[:expires] && Time.at(fields[:expires]), same_site: fields[:same_site]&.to_sym)
    rescue ArgumentError
      nil
    end

    def encode(desktop)
      claim(desktop)
      source = @source.value
      source.empty? ? { config: @config } : { config: @config, source: }
    end

    def receive(kind, value)
      case kind
      when "status"
        BLANK.merge(value.transform_keys(&:to_sym)).each do |field, now|
          @status.fetch(field).value = [now] unless status(field) == now
        end
      when "load" then @on_load&.call
      when "message" then @on_message&.call(value)
      end
    end

    def navigate?(url)
      return true unless @on_navigate

      answer = @on_navigate.call(url.dup.freeze)
      raise TypeError, "on_navigate must return true or false" unless [true, false].include?(answer)

      answer
    end
  end

  class Desktop
    def web_views = @web_views ||= {}
  end

  class Builder
    def web_view(view, width: nil, height: nil)
      raise TypeError, "expected a GPUI::WebView" unless view.is_a?(WebView)
      [width, height].compact.each do |side|
        raise TypeError, "expected integer width and height" unless side.is_a?(Integer)
        raise ArgumentError, "view dimensions must be in 1..65535" unless side.between?(1, 65_535)
      end

      append(WebPage.new(view, width, height))
    end
  end

  class Session
    def web_event(id, kind, json)
      view = @desktop.web_views[id]
      return false unless @active && view && !@desktop.closed?

      in_window { view.send(:receive, kind, JSON.parse(json)) }
      # The platform reports progress often; redraw for it only where it is shown.
      @dirty = true unless kind == "status"
      busy?
    end

    def web_navigate(id, url)
      view = @desktop.web_views[id]
      return false unless @active && view && !@desktop.closed?

      @dirty = true
      in_window { view.send(:navigate?, url) }
    end

    private def encode_web_page(node)
      raise ArgumentError, "a web view can be shown once in a frame" if @web_pages[node.view.id]

      @web_pages[node.view.id] = true
      { kind: :web_view, id: node.view.id, width: node.width, height: node.height, **node.view.send(:encode, @desktop) }.compact
    end
  end

  class Windows
    def web_event(route, id, kind, json) = @active[route]&.web_event(id, kind, json) || false
    def web_navigate(route, id, url) = @active[route]&.web_navigate(id, url) || false
  end

  def self.dispatch_web_event(route, id, kind, json)
    @windows.web_event(route, id, kind, json)
  rescue Exception => error
    @callback_error ||= error
    raise
  end

  def self.dispatch_web_navigate(route, id, url)
    @windows.web_navigate(route, id, url)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_web_event, :dispatch_web_navigate
end
