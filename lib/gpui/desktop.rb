# frozen_string_literal: true

require_relative "focus_keys"

module GPUI
  SystemStatus = Data.define(:power_mode, :thermal_state) do
    def initialize(power_mode:, thermal_state:)
      raise ArgumentError, "unknown power mode" unless %i[unknown low_power balanced high_power].include?(power_mode)
      raise ArgumentError, "unknown thermal state" unless %i[nominal fair serious critical].include?(thermal_state)
      super
    end
  end

  Environment = Data.define(:keyboard_layout, :keyboard_name, :text_scale, :reduce_motion)
  WindowInfo = Data.define(:x, :y, :width, :height, :scale_factor, :display, :active, :fullscreen, :maximized, :appearance,
                           :refresh_rate, :tab_bar, :prompting, :accessible, :borderless, :restore, :inner, :decorations, :tiled) do
    def initialize(refresh_rate: nil, tab_bar: false, prompting: false, accessible: false, borderless: false,
                   restore: nil, inner: nil, decorations: :server, tiled: [].freeze, **info)
      super
    end
  end
  DisplayInfo = Data.define(:index, :primary, :x, :y, :width, :height, :visible, :uuid) do
    def initialize(uuid: nil, **info)
      super
    end
  end

  InputState = Data.define(:x, :y, :shift, :alt, :control, :platform, :capslock, :keyboard, :hovered, :dragging, :pending_keys)
  PlatformInfo = Data.define(:os, :compositor, :auto_hide_scrollbars, :mixed_paths, :text_rendering, :window_controls, :buttons, :gpu,
                             :gpu_driver, :software_rendering) do
    def initialize(gpu_driver: nil, software_rendering: false, **info)
      super
    end
  end

  FontMetrics = Data.define(:family, :size, :ascent, :descent, :cap_height, :x_height, :em_width, :digit_width, :units_per_em, :glyph_box) do
    def initialize(glyph_box: nil, **metrics)
      super
    end
  end
  TextSize = Data.define(:width, :ascent, :descent) do
    def height = ascent + descent
  end

  Credential = Data.define(:username, :secret) do
    def initialize(username:, secret:)
      raise TypeError, "expected credential Strings" unless username.is_a?(String) && secret.is_a?(String)
      raise ArgumentError, "invalid user name" if username.empty? || !username.valid_encoding? || username.include?("\0")
      raise ArgumentError, "secret must be 1..65536 bytes" unless secret.bytesize.between?(1, 65_536)

      super(username: username.dup.freeze, secret: secret.b.freeze)
    end

    # Logs and error reports print objects, so never show the secret.
    def inspect
      "#<GPUI::Credential username=#{username.inspect} secret=[hidden]>"
    end
    alias_method :to_s, :inspect

    def pretty_print(printer)
      printer.text(inspect)
    end
  end

  # The native event loop drains requests after Ruby returns. Keep Ruby callbacks
  # here, not in native futures, and release all of them when their window closes.
  class Desktop
    include FocusKeys

    Notification = Data.define(:token, :labels, :callback)
    private_constant :Notification

    def self.identity(identifier, name)
      return if identifier.nil? && name.nil?
      raise ArgumentError, "app_name requires app_id" if identifier.nil?
      raise TypeError, "app_id must be a String" unless identifier.is_a?(String)
      unless identifier.bytesize <= 255 && identifier.match?(/\A[A-Za-z][A-Za-z0-9-]*(?:\.[A-Za-z0-9-]+)+\z/)
        raise ArgumentError, "expected a reverse-domain app_id"
      end
      name = identifier.split(".").last if name.nil?
      raise TypeError, "app_name must be a String" unless name.is_a?(String)
      raise ArgumentError, "invalid app_name" if name.strip.empty? || name.include?("\0")
      { identifier: identifier.dup.freeze, name: name.dup.freeze }.freeze
    end

    def initialize(identity)
      @identity = identity
      @notifications = {}
      @requests = []
      @callbacks = {}
      @next_ticket = 0
      @closed = false
      @focus_revision = 0
    end

    # Focus the input, button, surface or scope with this key at the next draw.
    def focus(key)
      check_context
      raise ArgumentError, "expected a focus key" if key.nil?

      request_focus(normalize_focus_key(key))
    end

    # Leave every control without the focus.
    def blur
      check_context
      request_focus(false)
    end

    # The wanted key, or false for none, and the number of the request.
    attr_reader :focus_request

    def drop_focus_request
      @focus_request = nil
    end

    # Close every window without asking and return from GPUI.run.
    def quit
      enqueue(:quit)
    end

    # Queued requests can hold secrets.
    def inspect
      "#<GPUI::Desktop closed=#{@closed}>"
    end

    # Metadata travels with the text and is meant for this application.
    def copy(text, metadata: nil)
      note = metadata.nil? ? {} : { metadata: string(metadata) }
      enqueue(:copy, text: string(text, empty: true), **note)
    end

    def paste_metadata(&callback)
      request(:paste_metadata, callback)
    end

    def paste(&callback)
      request(:paste, callback)
    end

    def copy_image(image)
      bytes = image.is_a?(ImageAsset) ? image.bytes : image
      # Reuse the size and header checks of Builder#image_bytes.
      Builder.new(Style.new).image_bytes(bytes)
      enqueue(:copy_image, bytes: bytes.unpack1("H*"))
    end

    # Another program owns the clipboard. An image that cannot be displayed is nil.
    def paste_image(&callback)
      raise ArgumentError, "missing result block" unless callback

      request(:paste_image, ->(hex) { callback.call(hex && ImageAsset.new([hex].pack("H*"))) })
    end

    def paste_paths(&callback)
      request(:paste_paths, callback)
    end

    # Hold off idle sleep until allow_sleep or until this window closes.
    def prevent_sleep(reason, &callback)
      reason = string(reason)
      allow_sleep if @sleep_ticket
      request(:prevent_sleep, callback || ->(_) {}, reason:)
      @sleep_ticket = @next_ticket
      nil
    end

    # Reply nil on success, or the reason the system gave.
    def register_url_scheme(scheme, &callback)
      scheme = string(scheme)
      raise ArgumentError, "expected a URL scheme name" unless scheme.match?(/\A[a-z][a-z0-9+.-]*\z/i)

      request(:register_url_scheme, callback, scheme:)
    end

    def allow_sleep
      enqueue(:allow_sleep)
      @callbacks.delete(@sleep_ticket)
      @sleep_ticket = nil
    end

    def system_status(&callback)
      raise ArgumentError, "missing result block" unless callback

      request(:system_status, ->(pair) { callback.call(SystemStatus.new(*pair.map(&:to_sym))) })
    end

    # Keychain failures are answers: a user can deny access.
    def store_credential(url, username, secret, replace: true, &callback)
      entry = Credential.new(username:, secret:)
      request(:store_credential, callback, url: string(url), username: string(entry.username),
                                           secret: entry.secret.unpack1("H*"), replace: boolean(replace))
    end

    def read_credential(url, &callback)
      raise ArgumentError, "missing result block" unless callback

      decode = lambda do |(username, secret, error)|
        # Another program can store an item this class does not accept.
        begin
          found = Credential.new(username:, secret: [secret].pack("H*")) if username
        rescue ArgumentError
          error = "stored credential is not supported"
        end
        callback.call(found, error)
      end
      request(:read_credential, decode, url: string(url))
    end

    def delete_credential(url, &callback)
      request(:delete_credential, callback, url: string(url))
    end

    def window_info(&callback)
      raise ArgumentError, "missing result block" unless callback

      request(:window_info, lambda { |info|
        info = info.transform_keys(&:to_sym)
        callback.call(WindowInfo.new(**info, appearance: info.fetch(:appearance).to_sym, decorations: info.fetch(:decorations).to_sym,
                                             restore: info.fetch(:restore).freeze, inner: info.fetch(:inner).freeze,
                                             tiled: info.fetch(:tiled).map(&:to_sym).freeze))
      })
    end

    def displays(&callback)
      raise ArgumentError, "missing result block" unless callback

      request(:displays, lambda { |list|
        callback.call(list.map { |info| DisplayInfo.new(**info.transform_keys(&:to_sym), visible: info.fetch("visible").freeze) }.freeze)
      })
    end

    # Previewing the same file again closes the preview.
    def preview_file(path)
      enqueue(:preview_file, path: File.expand_path(string(path)))
    end

    def show_character_palette
      enqueue(:show_character_palette)
    end

    def merge_windows
      enqueue(:merge_windows)
    end

    def move_tab_to_new_window
      enqueue(:move_tab_to_new_window)
    end

    def toggle_tab_overview
      enqueue(:toggle_tab_overview)
    end

    def environment(&callback)
      raise ArgumentError, "missing result block" unless callback

      request(:environment, ->(here) { callback.call(Environment.new(**here.transform_keys(&:to_sym))) })
    end

    def input_state(&callback)
      raise ArgumentError, "missing result block" unless callback

      request(:input_state, ->(state) { callback.call(InputState.new(**state.transform_keys(&:to_sym))) })
    end

    def platform(&callback)
      raise ArgumentError, "missing result block" unless callback

      decode = lambda do |info|
        info = info.transform_keys(&:to_sym)
        buttons = info[:buttons]&.to_h { |side, names| [side.to_sym, names.map(&:to_sym)] }
        callback.call(PlatformInfo.new(**info, text_rendering: info.fetch(:text_rendering).to_sym,
                                               window_controls: info.fetch(:window_controls).map(&:to_sym), buttons:))
      end
      request(:platform, decode)
    end

    # The block receives the families the files added and the reason if any of them failed.
    def load_font(*paths, &callback)
      raise ArgumentError, "missing result block" unless callback

      raise ArgumentError, "expected 1..64 font files" unless paths.length.between?(1, 64)

      decode = ->(result) { result.is_a?(String) ? callback.call([], result) : callback.call(result, nil) }
      request(:load_font, decode, paths: paths.map { |path| File.expand_path(string(path)) })
    end

    def font_names(&callback)
      request(:font_names, callback)
    end

    def font_metrics(family, size:, weight: :normal, italic: false, &callback)
      raise ArgumentError, "missing result block" unless callback

      decode = ->(found) { callback.call(found && FontMetrics.new(**found.transform_keys(&:to_sym))) }
      request(:font_metrics, decode, family: string(family), **face(size, weight, italic))
    end

    # Load families in the background, so the first text that uses them does not wait.
    def warm_fonts(*families, weight: :normal, italic: false)
      raise ArgumentError, "expected 1..64 font families" unless families.length.between?(1, 64)

      enqueue(:warm_fonts, families: families.map { |family| string(family) }, weight: GPUI.send(:font_weight, weight), italic: slant(italic))
    end

    # Measure one line without drawing it. Without a font, use the system font.
    def measure_text(text, size:, font: nil, weight: :normal, italic: false, &callback)
      raise ArgumentError, "missing result block" unless callback

      text = string(text, empty: true)
      raise ArgumentError, "expected one line of text" if text.match?(/[\r\n]/)

      decode = ->(size) { callback.call(TextSize.new(**size.transform_keys(&:to_sym))) }
      request(:measure_text, decode, text:, family: font && string(font), **face(size, weight, italic))
    end

    # Opaque bytes for restore_window_state, or nil outside macOS and in full screen.
    def window_state(&callback)
      raise ArgumentError, "missing result block" unless callback

      request(:window_state, ->(state) { callback.call(state && [state].pack("H*")) })
    end

    # Only restore bytes this application saved itself.
    def restore_window_state(state)
      raise TypeError, "expected saved window bytes" unless state.is_a?(String)
      raise ArgumentError, "expected 1..1048576 bytes" unless state.bytesize.between?(1, 1_048_576)

      enqueue(:restore_window_state, state: state.unpack1("H*"))
    end

    def decorations=(mode)
      enqueue(:decorations, mode: choice(mode, %i[client server]))
    end

    def client_inset=(value)
      enqueue(:client_inset, value: position(value, 0).fetch(:x))
    end

    # One radius, or four clockwise from the top left.
    def client_corners=(radii)
      radii = [radii] * 4 if radii.is_a?(Integer)
      raise ArgumentError, "expected one or four radii" unless radii.is_a?(Array) && radii.length == 4

      enqueue(:client_corners, radii: radii.each_slice(2).flat_map { |x, y| position(x, y).values })
    end

    def exclusive_zone=(value)
      raise TypeError, "expected integer pixels" unless value.is_a?(Integer)
      raise ArgumentError, "expected -1..65535 pixels" unless value.between?(-1, 65_535)

      enqueue(:exclusive_zone, value:)
    end

    # Mark or unmark every menu item that runs this command.
    def check_command(name, checked)
      raise TypeError, "expected Symbol command" unless name.is_a?(Symbol)

      enqueue(:check_command, command: name.name, checked: boolean(checked))
    end

    def text_rendering=(mode)
      enqueue(:text_rendering, mode: choice(mode, %i[platform_default subpixel grayscale]))
    end

    def cancel_drag
      enqueue(:cancel_drag)
    end

    # The pointer shape for the drag in progress. Without one, nothing changes.
    def drag_cursor=(cursor)
      enqueue(:drag_cursor, cursor: choice(cursor, StyleDetails::CURSORS))
    end

    # One pointer shape for the whole window, whatever is under the pointer. nil returns to the elements' own.
    def window_cursor=(cursor)
      enqueue(:window_cursor, cursor: cursor.nil? ? nil : choice(cursor, StyleDetails::CURSORS))
    end

    # Call while a mouse button is held.
    def start_move
      enqueue(:start_move)
    end

    # Areas are [x, y, width, height]. An empty list lets every click through; nil restores the window.
    def input_region=(areas)
      enqueue(:input_region, areas: areas&.then { |list| input_areas(list) })
    end

    def tabs(&callback)
      request(:tabs, callback)
    end

    def tab_group=(name)
      enqueue(:tab_group, name: name&.then { |text| string(text) })
    end

    # The macOS Find pasteboard shares the current search between applications.
    def search_text=(text)
      enqueue(:set_search_text, text: string(text))
    end

    def search_text(&callback)
      request(:search_text, callback)
    end

    # The Linux primary selection, pasted with the middle mouse button.
    def copy_selection(text)
      enqueue(:copy_selection, text: string(text, empty: true))
    end

    def paste_selection(&callback)
      request(:paste_selection, callback)
    end

    def reduce_motion=(value)
      enqueue(:reduce_motion, value: boolean(value))
    end

    def cursor_hiding=(mode)
      enqueue(:cursor_hiding, mode: choice(mode, %i[never typing typing_and_action]))
    end

    def appearance=(mode)
      enqueue(:force_appearance, mode: mode.nil? ? nil : choice(mode, %i[light dark]))
    end

    def dock_icon=(value)
      enqueue(:dock_icon, value: boolean(value))
    end

    def hide_other_applications
      other_applications(:hide_other_applications)
    end

    def show_other_applications
      other_applications(:show_other_applications)
    end

    def toggle_borderless_fullscreen
      enqueue(:toggle_borderless_fullscreen)
    end

    # Zoom or minimize, whichever the user chose for a double click on a titlebar.
    def titlebar_double_click
      enqueue(:titlebar_double_click)
    end

    def titlebar_visible=(value)
      enqueue(:titlebar_visible, value: boolean(value))
    end

    def traffic_lights(x, y)
      enqueue(:traffic_lights, **position(x, y))
    end

    def background=(mode)
      enqueue(:background, mode: choice(mode, %i[opaque transparent blurred]))
    end

    def start_resize(edge)
      edges = %i[top top_right right bottom_right bottom bottom_left left top_left]
      enqueue(:start_resize, edge: choice(edge, edges))
    end

    def show_window_menu(x, y)
      enqueue(:show_window_menu, **position(x, y))
    end

    def choose_paths(files: true, directories: false, multiple: false, prompt: nil, &callback)
      [files, directories, multiple].each do |option|
        raise TypeError, "expected boolean picker option" unless option.equal?(true) || option.equal?(false)
      end
      raise ArgumentError, "choose files or directories" unless files || directories

      request(:choose_paths, callback, files:, directories:, multiple:, prompt: prompt.nil? ? nil : string(prompt))
    end

    def save_path(directory:, name: nil, &callback)
      unless name.nil?
        name = string(name)
        raise ArgumentError, "expected a file name" if name.match?(%r{[/\\]}) || %w[. ..].include?(name)
      end
      request(:save_path, callback, directory: File.expand_path(string(directory)), name:)
    end

    def prompt(message, detail: nil, buttons: ["OK"], level: :info, default: nil, cancel: nil, &callback)
      raise TypeError, "expected an array of button titles" unless buttons.is_a?(Array)
      raise ArgumentError, "expected 1..8 buttons" unless buttons.length.between?(1, 8)

      roles = { default:, cancel: }.compact
      unless roles.values.all? { |index| index.is_a?(Integer) && index.between?(0, buttons.length - 1) }
        raise ArgumentError, "default and cancel must be button indexes"
      end
      raise ArgumentError, "default and cancel must differ" if roles.length == 2 && default == cancel

      request(:prompt, callback || ->(_) {}, message: string(message), level: severity(level),
              buttons: buttons.map { |title| string(title) }, detail: detail.nil? ? nil : string(detail), **roles)
    end

    def reveal(path)
      enqueue(:reveal, path: File.expand_path(string(path)))
    end

    def open_url(url)
      url = string(url)
      unless url.match?(%r{\Ahttps?://[^/?#[:space:]]+}i) && !url.match?(/[[:cntrl:][:space:]]/)
        raise ArgumentError, "expected an HTTP or HTTPS URL"
      end

      enqueue(:open_url, url:)
    end

    def title=(text)
      enqueue(:title, text: string(text, empty: true))
    end

    # Mark unsaved changes. Only macOS shows this, in the close button.
    def edited=(value)
      raise TypeError, "expected boolean edited state" unless [true, false].include?(value)

      enqueue(:edited, value:)
    end

    def document_path=(path)
      enqueue(:document_path, path: path.nil? ? nil : File.expand_path(string(path)))
    end

    # The operating system chooses the application, so pass only trusted paths.
    def open_path(path)
      enqueue(:open_path, path: File.expand_path(string(path)))
    end

    def add_recent_document(path)
      enqueue(:add_recent_document, path: File.expand_path(string(path)))
    end

    def request_attention
      enqueue(:request_attention)
    end

    def bell
      enqueue(:bell)
    end

    def activate
      enqueue(:activate)
    end

    def maximize
      enqueue(:maximize)
    end

    def minimize
      enqueue(:minimize)
    end

    def resize(width, height)
      raise TypeError, "expected integer dimensions" unless width.is_a?(Integer) && height.is_a?(Integer)
      unless width.between?(1, 65_535) && height.between?(1, 65_535)
        raise ArgumentError, "window dimensions must be in 1..65535"
      end

      enqueue(:resize, width:, height:)
    end

    def hide_application
      unless WindowFeatures.temporary_hide?
        check_context
        raise NotImplementedError, "temporary application hiding requires macOS"
      end

      enqueue(:hide_application)
    end

    def toggle_fullscreen
      enqueue(:toggle_fullscreen)
    end

    def close
      enqueue(:close)
      @closed = true
      GPUI.tasks.close
    end

    def closed?
      @closed
    end

    # A non-modal, in-window notice. It never asks for system permissions.
    def notify(message, duration: 3, level: :info)
      check_context
      text = string(message)
      severity(level)
      unless (duration.is_a?(Integer) || duration.is_a?(Float)) && duration.positive? && duration.to_f.finite?
        raise ArgumentError, "expected a finite positive duration"
      end

      @expiry&.cancel
      @notice = { text:, level: }.freeze
      @expiry = GPUI.tasks.after(duration) { @notice = nil }
      nil
    end

    attr_reader :notice

    def system_notification(title, tag:, body: "", actions: {}, &callback)
      raise ArgumentError, "system notifications require app_id" unless @identity
      raise TypeError, "expected notification actions" unless actions.is_a?(Hash)
      tag = string(tag)
      labels = actions.to_h { |key, value| [string(key), string(value)] }
      title = string(title)
      body = string(body, empty: true)
      dismiss_notification(tag) if @notifications.key?(tag)
      # A logical tag can be reused before a delayed OS response arrives.
      token = "#{@next_ticket += 1}:#{tag}"
      enqueue(:notification, tag: token, title:, body:, actions: labels.to_a)
      @notifications[tag] = Notification.new(token, labels, callback)
      nil
    end

    def dismiss_notification(tag)
      raise ArgumentError, "system notifications require app_id" unless @identity
      tag = string(tag)
      check_context
      if (entry = @notifications.delete(tag))
        enqueue(:dismiss_notification, tag: entry.token)
      end
      nil
    end

    def notification_response(token, action)
      tag = token.partition(":").last
      entry = @notifications[tag]
      return false if @closed || !entry || entry.token != token
      return false if action && !entry.labels.key?(action)

      @notifications.delete(tag)
      return false unless entry.callback

      entry.callback.call(action)
      true
    end

    def pending?
      !@requests.empty?
    end

    def drain
      current, @requests = @requests, []
      current
    end

    def stop
      @closed = true
      @callbacks.clear
      @notifications.clear
      @requests.clear
      @notice = nil
      web_views.each_value { |view| view.send(:release) }
      web_views.clear
    end

    def reply(ticket, data, error)
      callback = @callbacks.delete(ticket)
      return false unless callback && !@closed
      raise IOError, error if error

      value = JSON.parse(data)
      value.each(&:freeze) if value.is_a?(Array)
      callback.call(value.freeze)
      true
    end

    private

    def check_context
      raise "window is closing" if @closed
      raise "use the owning window callback" unless Thread.current[:gpui_desktop].equal?(self)
    end

    def request_focus(key)
      @focus_request = [key, @focus_revision += 1].freeze
      nil
    end

    def boolean(value)
      raise TypeError, "expected true or false" unless [true, false].include?(value)
      value
    end

    def choice(value, allowed)
      raise ArgumentError, "expected one of #{allowed.join(", ")}" unless allowed.include?(value)
      value
    end

    def position(x, y)
      raise TypeError, "expected integer pixels" unless x.is_a?(Integer) && y.is_a?(Integer)
      raise ArgumentError, "pixels must be in 0..65535" unless [x, y].all? { |value| value.between?(0, 65_535) }
      { x:, y: }
    end

    def face(size, weight, italic)
      raise ArgumentError, "font size must be in 1..65535" unless size.is_a?(Integer) && size.between?(1, 65_535)

      { size:, weight: GPUI.send(:font_weight, weight), italic: slant(italic) }
    end

    def slant(italic) = italic == :oblique ? italic : boolean(italic)

    def input_areas(areas)
      raise TypeError, "expected an Array of areas" unless areas.is_a?(Array) && areas.all?(Array)
      raise ArgumentError, "expected at most 256 areas" if areas.length > 256

      areas.each do |area|
        raise ArgumentError, "expected [x, y, width, height]" unless area.length == 4
        raise TypeError, "expected integer pixels" unless area.all?(Integer)
        unless area.all? { |value| value.between?(0, 65_535) } && area.last(2).all?(&:positive?)
          raise ArgumentError, "area outside 0..65535 pixels"
        end
      end
    end

    def other_applications(kind)
      unless WindowFeatures.temporary_hide?
        check_context
        raise NotImplementedError, "hiding other applications requires macOS"
      end

      enqueue(kind)
    end

    def severity(level)
      raise ArgumentError, "unknown level" unless %i[info warning critical].include?(level)
      level
    end

    def string(value, empty: false)
      raise TypeError, "expected a String" unless value.is_a?(String)
      text = value.encode(Encoding::UTF_8)
      if (!empty && text.empty?) || !text.valid_encoding? || text.include?("\0")
        raise ArgumentError, "expected valid UTF-8 text without NUL"
      end
      text.freeze
    end

    def request(kind, callback, **options)
      raise ArgumentError, "missing result block" unless callback

      ticket = @next_ticket += 1
      enqueue(kind, ticket:, **options)
      @callbacks[ticket] = callback
      nil
    end

    def enqueue(kind, **payload)
      check_context
      @requests << JSON.generate(kind:, **payload)
      nil
    end
  end

  def self.desktop
    Thread.current[:gpui_desktop] || raise("use desktop inside on_open or a window callback")
  end

  class Session
    def notification_response(tag, action)
      @dirty = true if in_window { @desktop.notification_response(tag, action) }
    end

    def drain_effects
      @desktop.drain
    end

    def reply(ticket, data, error)
      @dirty = true if in_window { @desktop.reply(ticket, data, error) }
    end
  end

  class Windows
    def notification_response(id, tag, action)
      @active[id]&.notification_response(tag, action)
    end

    def effects
      @active.flat_map { |id, session| session.drain_effects.map { |command| [id, command] } }
    end

    def reply(id, ticket, data, error)
      @active[id]&.reply(ticket, data, error)
    end
  end

  def self.dispatch_desktop(route, ticket, data, error)
    @windows.reply(route, ticket, data, error)
    nil
  rescue Exception => exception # Preserve the Ruby callback for re-raise after native teardown.
    @callback_error ||= exception
    raise
  end
  private_class_method :dispatch_desktop

  def self.dispatch_notification(route, tag, action)
    @windows.notification_response(route, tag, action)
    nil
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_notification
end
