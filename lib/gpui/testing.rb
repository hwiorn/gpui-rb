# frozen_string_literal: true

require "gpui"

module GPUI
  module Testing
    # One synchronous, headless window. Does not poll timers, media or platform requests.
    class Driver
      # Wrap top-level definitions, not arbitrary side effects. Only load trusted Ruby.
      def self.load(path)
        raise ArgumentError, "nested app capture" if Thread.current.thread_variable_get(:gpui_headless)

        windows = []
        capture = lambda do |options, render|
          windows << [options, render]
          nil
        end
        HEADLESS.call(capture) { Kernel.load(File.expand_path(path), true) }
        raise ArgumentError, "expected exactly one GPUI.run or GPUI.app" unless windows.size == 1

        options, render = windows.first
        new(**options, &render)
      end

      # Capture a window group without installing a process-wide application.
      class Group
        def initialize
          @windows = []
        end

        def capture(app_id:, app_name:)
          raise ArgumentError, "expected a single window group" if @identity

          @identity = { app_id:, app_name: }
          yield self
        end

        def window(**options, &render)
          raise ArgumentError, "window requires a block" unless render

          if @instances
            raise RuntimeError, "open a window from an active callback" unless Thread.current[:gpui_desktop]

            @instances << Driver.new(**@identity.merge(options), &render)
          else
            @windows << [@identity.merge(options), render]
          end
          nil
        end

        def drivers
          raise ArgumentError, "expected at least one window" if @windows.empty?

          instances = []
          begin
            @windows.each { |options, render| instances << Driver.new(**options, &render) }
            @instances = instances
          rescue Exception
            instances.each(&:close)
            raise
          end
        end

        def call(*)
          raise ArgumentError, "expected GPUI.windows"
        end
      end
      private_constant :Group

      def self.load_windows(path)
        raise ArgumentError, "nested app capture" if Thread.current.thread_variable_get(:gpui_headless)

        group = Group.new
        HEADLESS.call(group) { Kernel.load(File.expand_path(path), true) }
        group.drivers
      end

      HEADLESS = lambda do |handler, &run|
        thread = Thread.current
        previous = thread.thread_variable_get(:gpui_headless)
        thread.thread_variable_set(:gpui_headless, handler)
        run.call
      ensure
        thread.thread_variable_set(:gpui_headless, previous)
      end

      private_constant :HEADLESS

      def initialize(**options, &render)
        raise ArgumentError, "window requires a block" unless render

        @requests = []
        @session = Session.new(**options, &render)
        dispatch do
          initial = @session.snapshot
          @session.start
          options[:on_open] ? @session.snapshot : initial
        end
      end

      def close
        session = @session
        @session = @frame = @hover_target = nil
        @requests.clear
        session&.close
      end

      def closed?
        @session.nil?
      end

      def snapshot
        JSON.generate(frame)
      end

      def refresh
        dispatch { @session.snapshot }
      end

      def resize(width, height)
        unless [width, height].all? { |n| n.is_a?(Integer) && n.between?(1, 65_535) }
          raise ArgumentError, "invalid viewport"
        end

        dispatch { @session.snapshot if @session.resize(width, height) }
      end

      def activate(active)
        raise TypeError, "expected boolean activation" unless [true, false].include?(active)

        dispatch { @session.snapshot if @session.activation(active) }
      end

      def system_event(event)
        raise ArgumentError, "unknown system event" unless %i[sleep wake thermal reopen quit keyboard_layout displays text_scale
                                                                window_display button_layout pending_keys].include?(event)

        dispatch { @session.snapshot if @session.system_event(event) }
      end

      # Report a resolved keystroke to on_keystroke, whatever has focus.
      def keystroke(key, shift: false, alt: false, control: false, platform: false, function: false, character: nil)
        raise ArgumentError, "expected a key name" unless key.is_a?(String) && !key.empty? && key.valid_encoding?

        flags = [shift, alt, control, platform, function].each_with_index.sum { |on, bit| on ? 1 << bit : 0 }
        dispatch { @session.snapshot if @session.keystroke(key, flags, character) }
      end

      # Offer a key to on_key_intercept and return whether it was consumed.
      def intercept(key, shift: false, alt: false, control: false, platform: false, function: false, character: nil)
        raise ArgumentError, "expected a key name" unless key.is_a?(String) && !key.empty? && key.valid_encoding?

        flags = [shift, alt, control, platform, function].each_with_index.sum { |on, bit| on ? 1 << bit : 0 }
        consumed = false
        dispatch do
          consumed = @session.key_intercept(key, flags, character)
          @session.snapshot
        end
        consumed
      end

      def visible(value)
        raise TypeError, "expected boolean visibility" unless [true, false].include?(value)

        dispatch { @session.snapshot if @session.visibility(value) }
      end

      def missing_text(characters)
        unless characters.is_a?(Array) && !characters.empty? && characters.all? { |text| text.is_a?(String) && text.valid_encoding? && !text.empty? }
          raise ArgumentError, "expected missing characters"
        end

        dispatch { @session.snapshot if @session.missing_text(characters) }
      end

      def appearance(mode)
        raise ArgumentError, "unknown appearance" unless %i[light dark].include?(mode)

        dispatch { @session.snapshot if @session.appearance(mode.name) }
      end

      def open_urls(urls)
        unless urls.is_a?(Array) && !urls.empty? && urls.all? { |url| url.is_a?(String) && url.valid_encoding? }
          raise ArgumentError, "expected URL strings"
        end

        dispatch { @session.snapshot if @session.open_urls(urls.map(&:dup)) }
      end

      def request_close
        answer = nil
        dispatch do
          answer = @session.close_request
          @session.snapshot unless answer
        end
        close if answer
        answer
      end

      def texts
        nodes.filter_map do |node|
          case node["kind"]
          when "text", "interactive_text" then node.fetch("content").dup
          when "rich_text" then node.fetch("spans").map { |span| span.fetch("content") }.join
          when "text_layout"
            next unless %w[both foreground].include?(node.fetch("paint"))

            node["content"]&.dup || node.fetch("rich").fetch("spans").map { |span| span.fetch("content") }.join
          when "button" then node.fetch("label").dup unless node["appearance"]
          when "dock_tab" then node["name"]&.dup
          when "input" then (node["content"].empty? ? node["placeholder"] : node["content"]).dup
          end
        end
      end

      def text?(value)
        texts.include?(value)
      end

      def command(name)
        dispatch { @session.command(name) }
      end

      def press_link(label, occurrence: nil)
        matches = nodes.flat_map do |node|
          next [] unless node["kind"] == "interactive_text"

          node.fetch("links").select do |link|
            link.key?("id") && node.fetch("content").byteslice(link.fetch("start")...link.fetch("end")) == label
          end
        end
        link = choose_control(matches, "link", label, occurrence)
        dispatch { @session.snapshot(link.fetch("id")) }
      end

      def press(label, occurrence: nil, click_count: 1, shift: false, alt: false, control: false, platform: false,
                x: nil, y: nil, first_focus: false, **cause)
        raise ArgumentError, "invalid click count" unless click_count.is_a?(Integer) && click_count.positive?
        raise ArgumentError, "unknown keyword: #{(cause.keys - %i[keyboard key]).first.inspect}" unless (cause.keys - %i[keyboard key]).empty?
        raise TypeError, "expected boolean first_focus" unless [true, false].include?(first_focus)
        raise TypeError, "expected numeric x and y" unless [x, y].compact.all? { |value| value.is_a?(Integer) || value.is_a?(Float) }
        raise ArgumentError, "expected finite x and y" unless [x, y].compact.all?(&:finite?)
        raise ArgumentError, "expected both x and y" unless x.nil? == y.nil?

        button = find_control("button", "label", label, occurrence)
        raise ArgumentError, "disabled button: #{label}" if button["disabled"]

        click = ClickEvent.new(click_count:, shift:, alt:, control:, platform:, x:, y:, first_focus:, **cause)
        dispatch { @session.snapshot(button.fetch("id"), click) }
      end

      def hover(label, entered, occurrence: nil)
        raise TypeError, "expected boolean hover state" unless [true, false].include?(entered)

        button = find_control("button", "label", label, occurrence)
        id = button["hover_id"]
        unless id || (button["tooltip"].is_a?(Hash) && !button["disabled"])
          raise ArgumentError, "button has no active hover handler"
        end

        @hover_target = entered ? [button.fetch("id"), label.dup] : nil
        dispatch { @session.hover(id, entered) if id }
      end

      def pressure(amount, stage: 1, surface: 0)
        unless (amount.is_a?(Integer) || amount.is_a?(Float)) && amount.between?(0, 1)
          raise ArgumentError, "expected pressure in 0..1"
        end
        raise ArgumentError, "invalid pressure stage" unless stage.is_a?(Integer) && stage.between?(0, 2)

        id = surface_id(surface, :pressure)
        dispatch { @session.pressure(id, amount.to_f, stage) }
      end

      def fill(placeholder, value)
        id = input_id(placeholder)
        raise TypeError, "expected input string" unless value.is_a?(String)

        dispatch { @session.edit(id, value) }
      end

      def submit(placeholder)
        id = input_id(placeholder)
        dispatch { @session.submit(id) }
      end

      def drag(source, to:)
        from = drag_token("draggable", source)
        target = drag_token("drop_target", to)
        dispatch { @session.transfer(from, target) }
      end

      # Report what a page would: :status with the changed fields, :load, or :message with a JSON value.
      def web_event(kind, value = nil, view: 0)
        raise ArgumentError, "unknown web event" unless %i[status load message].include?(kind)

        id = web_page(view)
        dispatch do
          @session.web_event(id, kind.to_s, JSON.generate(value))
          @session.snapshot
        end
      end

      # Ask on_navigate as a page would and return its answer.
      def web_navigate(url, view: 0)
        WebView.address(url)
        id = web_page(view)
        answer = nil
        dispatch do
          answer = @session.web_navigate(id, url)
          @session.snapshot
        end
        answer
      end

      def pending_requests
        raise IOError, "closed driver" if closed?

        @requests.map { |request| request.fetch("kind").to_sym }.freeze
      end

      def reply(kind, value)
        raise IOError, "closed driver" if closed?

        request = @requests.first
        raise ArgumentError, "unexpected reply" unless request && request.fetch("kind").to_sym == kind
        value = value.bytes if kind == :paste_image && value.is_a?(ImageAsset)
        raise ArgumentError, "invalid #{kind} reply" unless valid_reply?(kind, value, request)

        value = value.unpack1("H*") if kind == :paste_image && value
        value = value.unpack1("H*") if kind == :window_state && value
        value = value.to_h.values if kind == :system_status
        value = value.to_h if %i[window_info environment input_state platform measure_text].include?(kind) || value.is_a?(FontMetrics)
        value = value.map(&:to_h) if kind == :displays
        if kind == :web_cookies
          value = value.is_a?(String) ? [nil, value] : [value.map { |cookie| cookie.to_h.merge(expires: cookie.expires&.to_f) }, nil]
        end
        if kind == :read_credential
          value = value.is_a?(Credential) ? [value.username, value.secret.unpack1("H*"), nil] : [nil, nil, value]
        end

        json = JSON.generate(value)
        @requests.shift
        dispatch do
          @session.reply(request.fetch("ticket"), json, nil)
          @session.snapshot
        end
      end

      def list_item(index, list: 0)
        raise IndexError, "unknown list" unless list.is_a?(Integer) && list >= 0

        target = nodes.select { |node| node["kind"] == "list" }[list]
        raise IndexError, "unknown list" unless target
        unless index.is_a?(Integer) && index.between?(0, target.fetch("count") - 1)
          raise IndexError, "item outside list"
        end

        dispatch do
          json = @session.list_items(target.fetch("id"), target.fetch("generation"), index, index + 1)
          target["children"] = JSON.parse(json)
          nil
        end
      end

      def measure_container(width:, height:, query: 0)
        raise IndexError, "unknown container query" unless query.is_a?(Integer) && query >= 0

        ContainerQuery.validate_measurement(width, height)
        target = nodes.select { |node| node["kind"] == "container_query" }[query]
        raise IndexError, "unknown container query" unless target

        dispatch do
          json = @session.container_content(target.fetch("id"), target.fetch("generation"), width, height)
          target["children"] = json ? [JSON.parse(json)] : []
          nil
        end
      end

      def select_row(index, table: 0)
        row_event(index, table, false)
      end

      def activate_row(index, table: 0)
        row_event(index, table, true)
      end

      def pointer(kind, x:, y:, surface: 0, button: nil, delta_x: 0, delta_y: 0,
                  shift: false, alt: false, control: false, platform: false, click_count: nil, first_mouse: false, stage: nil)
        raise ArgumentError, "invalid pointer event" unless %i[press release release_out move wheel].include?(kind)
        if !button.nil? && !%i[left middle right back forward].include?(button)
          raise ArgumentError, "invalid pointer button"
        end

        coords = [x, y, delta_x, delta_y].map do |value|
          unless (value.is_a?(Integer) || value.is_a?(Float)) && value.to_f.finite?
            raise ArgumentError, "expected finite pointer coordinates"
          end

          value.to_f
        end
        if kind != :release_out && (x.negative? || y.negative?)
          raise ArgumentError, "expected a surface-relative position"
        end
        raise ArgumentError, "wheel does not take a button" if kind == :wheel && button
        raise ArgumentError, "only wheel takes deltas" unless kind == :wheel || (delta_x.zero? && delta_y.zero?)

        clicks = %i[press release release_out].include?(kind)
        unless click_count.nil? ? !first_mouse || kind == :press : clicks && click_count.is_a?(Integer) && click_count.positive?
          raise ArgumentError, "invalid click count"
        end
        raise TypeError, "expected boolean first_mouse" unless [true, false].include?(first_mouse)
        raise ArgumentError, "only a press can activate the window" if first_mouse && kind != :press
        unless stage.nil? || (kind == :wheel && %i[started moved ended cancelled].include?(stage))
          raise ArgumentError, "invalid wheel stage"
        end

        button ||= :left if clicks
        stage ||= :moved if kind == :wheel
        id = surface_id(surface, kind)
        flags = modifiers(shift, alt, control, platform)
        dispatch { @session.pointer(id, kind.to_s, coords, button, flags, click_count || (clicks ? 1 : 0), first_mouse, stage) }
      end

      def key(kind, key, surface: 0, repeat: false, shift: false, alt: false, control: false, platform: false,
              function: false, character: nil)
        raise ArgumentError, "invalid key event" unless %i[key_down key_up].include?(kind)
        unless key.is_a?(String) && (key.encoding == Encoding::UTF_8 || key.ascii_only?) &&
               key.valid_encoding? && !key.empty? && !key.include?("\0") && key != "tab"
          raise ArgumentError, "expected a non-Tab UTF-8 key"
        end
        raise ArgumentError, "invalid key repeat" unless repeat == false || (repeat == true && kind == :key_down)

        id = surface_id(surface, kind)
        flags = modifiers(shift, alt, control, platform, function)
        dispatch { @session.key(id, kind, key, flags, repeat, character) }
      end

      private

      def frame
        @frame || raise(IOError, "closed driver")
      end

      def nodes(node = frame, &block)
        return enum_for(:nodes, node) unless block

        yield node
        node["children"]&.each { |child| nodes(child, &block) }
        nodes(node["child"], &block) if node["child"]
        nodes(node["appearance"], &block) if node["appearance"]
        # Only preflight failures are known without a native decoder.
        if node["kind"] == "image" && node["failed"] && node["fallback"].is_a?(Hash)
          nodes(node["fallback"], &block)
        end
        if @hover_target && node["kind"] == "button" && !node["disabled"] &&
           @hover_target == [node["id"], node["label"]] && node["tooltip"].is_a?(Hash)
          nodes(node.fetch("tooltip").fetch("child"), &block)
        end
      end

      def find_control(kind, key, name, occurrence = nil)
        matches = nodes.select { |node| node["kind"] == kind && node[key] == name }
        choose_control(matches, kind, name, occurrence)
      end

      def choose_control(matches, kind, name, occurrence)
        raise ArgumentError, "unknown #{kind}: #{name}" if matches.empty?
        unless occurrence.nil?
          unless occurrence.is_a?(Integer) && occurrence.between?(0, matches.size - 1)
            raise ArgumentError, "invalid occurrence"
          end
          return matches.fetch(occurrence)
        end
        raise ArgumentError, "ambiguous #{kind}: #{name}" if matches.size > 1

        matches.first
      end

      def drag_token(kind, index)
        raise IndexError, "invalid #{kind} index" unless index.is_a?(Integer) && index >= 0

        nodes.select { |node| node["kind"] == kind }.fetch(index).fetch("id")
      end

      def surface_id(index, kind)
        raise IndexError, "invalid surface index" unless index.is_a?(Integer) && index >= 0

        target = nodes.select { |node| node["kind"] == "interactive" }.fetch(index)
        raise ArgumentError, "surface does not handle #{kind}" unless target.fetch("events").include?(kind.to_s)

        target.fetch("id")
      end

      def modifiers(*values)
        raise ArgumentError, "expected boolean modifiers" unless values.all? { |value| value == true || value == false }

        values.each_with_index.sum { |value, index| value ? 1 << index : 0 }
      end

      def valid_reply?(kind, value, request)
        return !%i[prevent_sleep system_status window_info displays environment input_state platform load_font font_names measure_text web_cookies web_script].include?(kind) if value.nil?

        case kind
        when :prompt
          value.is_a?(Integer) && value.between?(0, request.fetch("buttons").size - 1)
        when :choose_paths
          value.is_a?(Array) && !value.empty? && (request.fetch("multiple") || value.size == 1) &&
            value.all? { |path| valid_path?(path) }
        when :save_path
          valid_path?(value)
        when :paste_image
          value.is_a?(String) && !Builder.new(Style.new).image_bytes(value).nil?
        when :prevent_sleep then [true, false].include?(value)
        when :environment then value.is_a?(Environment)
        when :input_state then value.is_a?(InputState)
        when :platform then value.is_a?(PlatformInfo)
        when :load_font then value.is_a?(String) ? value.valid_encoding? : names?(value)
        when :font_names then names?(value)
        when :font_metrics then value.is_a?(FontMetrics)
        when :measure_text then value.is_a?(TextSize)
        when :window_state then value.is_a?(String) && !value.empty?
        when :paste_metadata then value.is_a?(String) && value.valid_encoding?
        when :tabs then names?(value)
        when :search_text, :paste_selection then value.is_a?(String) && value.valid_encoding?
        when :window_info then value.is_a?(WindowInfo)
        when :displays then value.is_a?(Array) && value.all?(DisplayInfo)
        when :register_url_scheme, :store_credential, :delete_credential then value.is_a?(String)
        when :web_set_cookie, :web_delete_cookie, :web_clear_data then value.is_a?(String)
        when :web_cookies then value.is_a?(String) || (value.is_a?(Array) && value.all?(WebCookie))
        when :web_script then value.is_a?(Array) && value.size == 2 && (value[1].nil? || value[1].is_a?(String))
        when :read_credential then value.is_a?(String) || value.is_a?(Credential)
        when :system_status then value.is_a?(SystemStatus)
        when :paste_paths
          value.is_a?(Array) && !value.empty? && value.all? { |path| valid_path?(path) }
        when :paste
          value.is_a?(String) && value.valid_encoding?
        end
      end

      def names?(value)
        value.is_a?(Array) && value.all? { |name| name.is_a?(String) && name.valid_encoding? }
      end

      def valid_path?(value)
        value.is_a?(String) && value.valid_encoding? && !value.empty? && !value.include?("\0")
      end

      def web_page(index)
        raise IOError, "closed driver" if closed?

        page = nodes.select { |node| node["kind"] == "web_view" }[index] if index.is_a?(Integer) && index >= 0
        raise IndexError, "unknown web view" unless page

        page.fetch("id")
      end

      def input_id(placeholder)
        input = find_control("input", "placeholder", placeholder)
        raise ArgumentError, "read-only input" if input["read_only"]

        input.fetch("id")
      end

      def row_event(index, table, activate)
        target = nodes.find { |n| n["kind"] == "virtual_table" && n["id"].eql?(table) }
        raise IndexError, "unknown virtual table" unless target
        raise ArgumentError, "read-only table" unless target["generation"]
        raise ArgumentError, "table has no selection state" unless activate || target.key?("selected")
        raise IndexError, "invalid row" unless index.is_a?(Integer) && index.between?(0, target.fetch("count") - 1)

        dispatch { @session.select_row(table, target.fetch("generation"), index, activate) }
      end

      # Selection returns the same top-level patch or replacement as a native row event.
      def dispatch
        raise IOError, "closed driver" if closed?

        json = HEADLESS.call(->(*) { raise ArgumentError, "nested window" }) { yield }
        # Never execute platform effects. Only ticketed requests await a reply.
        @session.drain_effects.each do |wire|
          request = JSON.parse(wire)
          @requests << request if request.key?("ticket")
        end
        if json
          data = JSON.parse(json)
          if data.key?("patch")
            data["patch"].each { |index, child| frame.fetch("children")[index] = child }
          else
            @frame = data.fetch("replace", data)
          end
        end
        if @hover_target && nodes.none? { |n| n["kind"] == "button" && !n["disabled"] && [n["id"], n["label"]] == @hover_target }
          @hover_target = nil
        end
        self
      rescue StandardError
        close
        raise
      end
    end
  end
end
