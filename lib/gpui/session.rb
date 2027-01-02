# frozen_string_literal: true

require "json"
require_relative "checkout"

module GPUI
  class Session
    attr_reader :menus, :dock, :identity

    # Auxiliary actions outlive hit tests. Never reuse ordinary or lazy button
    # indices for an inline link or an accessibility action after a redraw.
    FIRST_AUXILIARY_ACTION = 1 << 52
    private_constant :FIRST_AUXILIARY_ACTION

    # Native listeners may outlive a frame. A token can survive a rebuild only
    # if that slot still owns exactly the same callback(s).
    class Listeners
      def initialize
        @next_token = 0
        @current = {}
      end

      def reset
        @previous, @current = @current, {}
      end

      def register(handler)
        id, previous = @previous.shift
        unless handler == previous
          id = @next_token
          @next_token += 1
        end
        @current[id] = handler
        id
      end

      def finish
        @previous = nil
      end

      def clear
        @previous = nil
        @current.clear
      end

      def [](id)
        raise KeyError, "invalid listener" unless id.is_a?(Integer) && id >= 0 && id < @next_token

        @current[id]
      end
    end
    private_constant :Listeners

    # A native focus handle belongs to a control, not its event token or row
    # reader index. Only carry slots forward while that owner stays on screen.
    class FocusSlots
      attr_reader :next_slot

      def initialize
        @current = {}
        @next_slot = 0
      end

      def reset
        @previous, @current = @current, {}
      end

      def register(kind, key, retire: nil)
        owner = [kind, key]
        slot = @previous[owner]&.shift
        if !slot || slot == retire
          slot = @next_slot
          @next_slot += 1
        end
        (@current[owner] ||= []) << slot
        slot
      end

      def finish
        @previous = nil
      end
    end
    private_constant :FocusSlots

    # Finalize identities once the window (or lazy row) is built. If multiple
    # indistinguishable controls shrink or grow, none may claim an old slot.
    class ControlScope
      Key = Data.define(:owner, :source, :count, :ordinal)

      def initialize
        @counts = Hash.new(0)
        @pending = []
      end

      def add(kind, node, &mount)
        handler = node.is_a?(Button) ? node.action : node.render
        source = handler.source_location || handler
        identity = if node.is_a?(Button)
                     node.focus_owner || [source, node.label]
                   else
                     node.focus_key || source
                   end
        owner = [kind, identity]
        ordinal = @counts[owner]
        raise ArgumentError, "duplicate #{kind} focus key" if node.focus_key && ordinal.positive?

        @counts[owner] += 1
        # Parent pointer surfaces mark child buttons before identities are finalized.
        wire = { kind: kind }
        @pending << [wire, owner, source, ordinal, mount]
        wire
      end

      def finish
        @pending.each do |wire, owner, source, ordinal, mount|
          wire.merge!(mount.call(Key.new(owner, source, @counts.fetch(owner), ordinal)))
        end
      end
    end
    private_constant :ControlScope

    def initialize(on_open: nil, on_resize: nil, on_activate: nil, on_close_request: nil, on_system_event: nil, on_open_urls: nil, on_appearance: nil, on_keystroke: nil, on_visibility: nil, on_key_intercept: nil, on_missing_text: nil, title: "GPUI", size: nil, resizable: true, fullscreen: false, features: nil,
                   theme: :plain, density: :normal, commands: Commands.new, app_id: nil, app_name: nil, &block)
      raise TypeError, "expected String title" unless title.is_a?(String)
      @identity = Desktop.identity(app_id, app_name)
      unless size.nil? || (size.is_a?(Array) && size.length == 2 && size.all?(Integer))
        raise TypeError, "expected [width, height] integers"
      end
      if size && !size.all? { |n| n.between?(1, 65_535) }
        raise ArgumentError, "window dimensions must be in 1..65535"
      end
      raise TypeError, "expected boolean resizable" unless [true, false].include?(resizable)
      raise TypeError, "expected boolean fullscreen" unless [true, false].include?(fullscreen)

      raise TypeError, "expected on_open proc" unless on_open.nil? || on_open.is_a?(Proc)
      raise TypeError, "expected on_resize proc" unless on_resize.nil? || on_resize.is_a?(Proc)
      raise TypeError, "expected on_activate proc" unless on_activate.nil? || on_activate.is_a?(Proc)
      raise TypeError, "expected on_close_request proc" unless on_close_request.nil? || on_close_request.is_a?(Proc)
      raise TypeError, "expected on_system_event proc" unless on_system_event.nil? || on_system_event.is_a?(Proc)
      raise TypeError, "expected on_open_urls proc" unless on_open_urls.nil? || on_open_urls.is_a?(Proc)
      raise TypeError, "expected on_appearance proc" unless on_appearance.nil? || on_appearance.is_a?(Proc)
      raise TypeError, "expected on_keystroke proc" unless on_keystroke.nil? || on_keystroke.is_a?(Proc)
      raise TypeError, "expected on_visibility proc" unless on_visibility.nil? || on_visibility.is_a?(Proc)
      raise TypeError, "expected on_key_intercept proc" unless on_key_intercept.nil? || on_key_intercept.is_a?(Proc)
      raise TypeError, "expected on_missing_text proc" unless on_missing_text.nil? || on_missing_text.is_a?(Proc)
      @on_open = on_open
      @on_resize = on_resize
      @on_activate = on_activate
      @activation = false
      @on_close_request = on_close_request
      @on_system_event = on_system_event
      @on_open_urls = on_open_urls
      @on_appearance = on_appearance
      @on_keystroke = on_keystroke
      @on_visibility = on_visibility
      @on_key_intercept = on_key_intercept
      @on_missing_text = on_missing_text
      @videos = []
      @tasks = Tasks.new
      @desktop = Desktop.new(@identity)
      @dependencies = {}
      @row_dependencies = {}
      @subscriptions = {}
      @window = { title: title.dup.freeze, size: size&.dup&.freeze, resizable:, fullscreen: }
      @window[:features] = WindowFeatures.encode(features, size) unless features.nil?
      raise ArgumentError, "choose fullscreen or maximized" if fullscreen && @window.dig(:features, :maximized)
      @window[:identity] = @identity if @identity
      @window[:observe_size] = true if @on_resize
      @window[:observe_activation] = true if @on_activate
      @window[:observe_close] = true if @on_close_request
      @window[:observe_system] = true if @on_system_event
      @window[:observe_appearance] = true if @on_appearance
      @window[:observe_keys] = true if @on_keystroke
      @window[:observe_visibility] = true if @on_visibility
      @window[:observe_intercept] = true if @on_key_intercept
      @window.freeze
      raise TypeError, "expected Commands" unless commands.is_a?(Commands)
      @commands = commands
      @menus = commands.menus
      @dock = commands.dock
      @disabled_shortcuts = Menu.disabled_shortcuts([*@menus, *@dock&.fetch(:items)])
      @options = { theme:, density: }
      @block = block
      @buttons = {}
      @action_slots = FocusSlots.new
      @inputs = {}
      @tables = []
      @lists = Viewports.new { |view| retire_nested(view) }
      @table_generation = 0
      @auxiliary = Listeners.new
      @pointers = Listeners.new
      @file_drops = Listeners.new
      @drop_targets = Listeners.new
      @focus_slots = FocusSlots.new
      @scrolls = ScrollRegistry.new(@lists)
      @image_stores = ImageStores.new
      @listeners = [@auxiliary, @pointers, @file_drops, @drop_targets]
      @registries = [*@listeners, @focus_slots, @action_slots, @scrolls, @image_stores]
    end

    def start
      @scrolls.start
      @image_stores.start
      @active = true
      subscribe
      if @on_open
        in_window { @on_open.call }
        @dirty = true
      end
    rescue Exception # Retire observers and handles even if construction aborts before the host takes ownership.
      close
      raise
    end

    def close
      @active = false
      @scrolls.close
      @image_stores.close
      @dirty = false
      retire_list_states
      retire_uniforms
      @lists.clear
      @desktop.stop
      # Retire both generations, including any partial frame left by a failed start.
      @listeners.each(&:clear)
      @previous_sources&.clear
      @drag_sources&.clear
      @event_scopes&.clear
      @text_callbacks&.clear
      @text_reports&.clear
      @paint_hooks&.clear
      @prepaint_values&.clear
      @buttons.clear
      @inputs.clear
      @tables.clear
      @frame = nil
      @videos.each(&:close)
      @videos.clear
      @tasks.close
      @subscriptions.each_value(&:call)
      @subscriptions.clear
    end

    def owns_callback?
      Thread.current[:gpui_desktop].equal?(@desktop) && !@desktop.closed?
    end

    def resize(width, height)
      return false unless @active && @on_resize && !@desktop.closed?
      return false if @viewport == [width, height]

      @viewport = [width, height]
      in_window { @on_resize.call(width, height) }
      @dirty = true
    end

    def activation(active)
      return false unless @active && @on_activate && !@desktop.closed?
      return false if @activation == active

      @activation = active
      in_window { @on_activate.call(active) }
      @dirty = true
    end

    def system_event(name)
      return false unless @active && @on_system_event && !@desktop.closed?

      in_window { @on_system_event.call(name.to_sym) }
      @dirty = true
    end

    def keystroke(key, flags, character = nil)
      return false unless @active && @on_keystroke && !@desktop.closed?

      event = key_event(key, flags, character)
      in_window { @on_keystroke.call(event) }
      @dirty = true
    end

    # Whether the window consumes the key before its fields and commands.
    def key_intercept(key, flags, character = nil)
      return false unless @active && @on_key_intercept && !@desktop.closed?

      event = key_event(key, flags, character)
      @dirty = true
      in_window { @on_key_intercept.call(event) }.equal?(true)
    end

    def visibility(visible)
      return false unless @active && @on_visibility && !@desktop.closed?
      return false if @visible == visible

      @visible = visible
      in_window { @on_visibility.call(visible) }
      @dirty = true
    end

    def missing_text(characters)
      return false unless @active && @on_missing_text && !@desktop.closed?

      in_window { @on_missing_text.call(characters) }
      @dirty = true
    end

    def appearance(mode)
      return false unless @active && @on_appearance && !@desktop.closed?
      return false if @appearance == mode

      @appearance = mode
      in_window { @on_appearance.call(mode.to_sym) }
      @dirty = true
    end

    def open_urls(urls)
      return false unless @active && @on_open_urls && !@desktop.closed?

      in_window { @on_open_urls.call(urls.map(&:freeze).freeze) }
      @dirty = true
    end

    # Only a user's request asks. desktop.close has already been decided.
    # Queue an accepted close behind everything the callback requested.
    def close_request
      return true unless @active && @on_close_request && !@desktop.closed?

      in_window do
        answer = close_answer
        @desktop.close if answer && !@desktop.closed?
        answer
      end
    end

    # The whole application may end. Another window can still refuse, so close nothing.
    def quit_request
      return true unless @active && @on_close_request && !@desktop.closed?

      in_window { close_answer }
    end

    private def close_answer
      answer = @on_close_request.call
      raise TypeError, "on_close_request must return true or false" unless [true, false].include?(answer)

      @dirty = true
      answer
    end

    def busy?
      return @desktop.pending? if @desktop.closed?

      @dirty || @tasks.busy? || @desktop.pending? || (@active && @videos.any?(&:busy?))
    end

    def poll
      return unless @active
      ran = in_window { @tasks.poll }
      return if @desktop.closed?

      # Reconcile on_open/timer changes before polling the visible players.
      # If a frame is already ready, send newly decoded pixels on the next tick.
      change = update(nil) if @dirty || ran
      @videos.each { |player| @dirty = true if player.poll }
      change || (update(nil) if @dirty)
    end

    def snapshot(id = nil, click = nil)
      @frame = frame(id, click)
      JSON.generate(@frame)
    end

    def update(id, click = nil)
      previous = @frame
      @frame = frame(id, click)
      children = @frame.fetch(:children)
      if previous && previous.except(:children) == @frame.except(:children) &&
          previous.fetch(:children).length == children.length
        changes = children.each_index.filter_map do |i|
          [i, children[i]] unless previous[:children][i] == children[i]
        end
        JSON.generate(patch: changes)
      else
        JSON.generate(replace: @frame)
      end
    end

    private def frame(id, click = nil)
      in_window { activate_action(id, click) } if id
      @accessible_id = 0
      @accessible_keys = {}
      @buttons.clear
      @event_scopes = {}
      @event_keys = {}
      @inputs.clear
      @tables.clear
      @list_focus = @lists.to_h { |view| [view.owner, view.focus_after(id)] }
      @lists.refresh
      @table_generation += 1
      @custom_keys = {}
      @paint_hooks = []
      @prepaint_values = {}
      @docks = {}
      @registries.each(&:reset)
      reset_drag
      @fade_id = 0
      @video_count = 0
      @scroll_id = 0
      @gif_id = 0
      @transition_keys = {}
      @sprite_id = 0
      @svg_id = 0
      @link_slot = 0
      @focus_found = false
      @text_callbacks = {}
      @image_cache_keys = {}
      @native_view_id = 0
      @web_pages = {}
      @splits = {}
      @dirty = false
      # Rows are read lazily during native drawing, which may be skipped for
      # an empty patch. Keep their subscriptions until the next batch arrives.
      @row_dependencies.each_value { |row| row.each_key { |state| row[state] = state.version } }
      root = track_reads(@dependencies = {}) { encode_root(GPUI.build(**@options, &@block), id) }
      @hovered_links&.delete_if { |slot, _| slot > @link_slot }
      @text_reports&.keep_if { |key, _| @text_callbacks[key] }
      @lists.finish_roots { |view| @image_stores.viewport(view) }
      retire_list_states(@table_generation)
      retire_uniforms(@table_generation)
      @row_dependencies.delete_if { |index, _| index >= @tables.size }
      @list_focus.clear
      shortcuts = bind_shortcuts
      @registries.each(&:finish)
      @videos.slice!(@video_count..).each(&:close)
      subscribe if @active
      root[:notice] = @desktop.notice if @desktop.notice
      wanted, revision = @desktop.focus_request
      if wanted == false
        root[:blur] = revision
      elsif !@focus_found
        miss_focus
      end
      root.merge({ window: @window, menus: @menus, dock: @dock, shortcuts: }.compact)
    end

    def command(name)
      in_window { @commands.dispatch(name) }
      snapshot
    end

    def select_row(id, generation, index, activate = true)
      return JSON.generate(patch: []) unless generation == @table_generation
      raise IndexError, "invalid table" unless id.is_a?(Integer) && id >= 0

      table = @tables.fetch(id)
      raise IndexError, "invalid row" unless index.is_a?(Integer) && index.between?(0, table.model.count - 1)
      raise ArgumentError, "read-only table" unless table.selected || table.activation

      in_window do
        table.selected.value = index if table.selected
        table.activation&.call(index) if activate
      end
      update(nil)
    end

    def rows(id, first, limit)
      raise IndexError, "invalid virtual range" unless id >= 0 && (limit - first).between?(0, 512)

      rows = []
      dependencies = {}
      track_reads(dependencies) do
        @tables.fetch(id).model.each_range(first, limit) { |_, cells| rows << cells.dup }
      end
      @row_dependencies[id] = dependencies
      subscribe if @active
      rows
    end

    def edit(id, value)
      input = input_for(id)
      raise IndexError, "unknown input" unless input

      raise ArgumentError, "read-only input" if input.read_only
      raise TypeError, "expected input string" unless value.is_a?(String)

      if input.state.value != value
        in_window do
          input.state.value = value.dup.freeze
          input.on_change&.call(input.state.value)
        end
      end
      snapshot
    end

    def submit(id)
      input = input_for(id)
      raise IndexError, "unknown input" unless input

      in_window { input.on_submit&.call(input.state.value.dup.freeze) }
      snapshot
    end

    # Seconds for content drawn on demand to answer a focus request.
    LATE_FOCUS = 1
    private_constant :LATE_FOCUS

    private

    def key_event(key, flags, character)
      KeyEvent.new(:key_down, key.dup.freeze, flags.anybits?(1), flags.anybits?(2),
                   flags.anybits?(4), flags.anybits?(8), false, character&.dup&.freeze, flags.anybits?(16))
    end

    def in_window
      previous = Thread.current[:gpui_tasks]
      desktop = Thread.current[:gpui_desktop]
      Thread.current[:gpui_tasks] = @tasks
      Thread.current[:gpui_desktop] = @desktop
      focus = @desktop.focus_request
      yield
    ensure
      @dirty = true unless focus.equal?(@desktop.focus_request)
      Thread.current[:gpui_tasks] = previous
      Thread.current[:gpui_desktop] = desktop
    end

    # Mark the control a focus request names. The bridge acts on each number once, so the
    # mark can stay while the control does.
    def grab(key)
      wanted, revision = @desktop.focus_request
      return {} if key.nil? || @focus_found || !key.eql?(wanted)

      late = @late_focus&.first == revision
      if @lazy_visuals
        # Other rows may still be drawn, and the bridge ignores a number it has seen.
        return late && monotonic < @late_focus.last ? { grab: revision } : {}
      end
      return {} if late

      @focus_found = true
      { grab: revision }
    end

    # Rows, tables and container queries are drawn after the frame, so give them a moment.
    # A key that names nothing then must not take the focus when it appears later.
    def miss_focus
      _, revision = @desktop.focus_request
      if @late_focus&.first != revision
        @late_focus = revision && [revision, monotonic + LATE_FOCUS]
      elsif revision && monotonic >= @late_focus.last
        @desktop.drop_focus_request
      end
    end

    def monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    def track_reads(dependencies)
      previous = Thread.current[:gpui_dependencies]
      Thread.current[:gpui_dependencies] = dependencies
      yield
    ensure
      Thread.current[:gpui_dependencies] = previous
    end

    def subscribe
      sources = @row_dependencies.values + @lists.map(&:dependencies)
      dependencies = sources.reduce(@dependencies) do |all, row|
        all.merge(row) { |_, first, later| [first, later].min }
      end
      @subscriptions.delete_if do |state, unsubscribe|
        stale = !dependencies.key?(state)
        unsubscribe.call if stale
        stale
      end
      dependencies.each do |state, version|
        @subscriptions[state] ||= state.subscribe { @dirty = true }
        @dirty = true if state.version != version
      end
    end

    def register_action(callback)
      return FIRST_AUXILIARY_ACTION + @auxiliary.register(callback) unless @lazy_visuals

      id = FIRST_AUXILIARY_ACTION + next_list_token
      @lazy_visuals.view.actions[id] = callback
      id
    end

    def auxiliary_action(id)
      token = id - FIRST_AUXILIARY_ACTION
      return @auxiliary[token] if token < FIRST_LIST_BUTTON

      @lists.each do |view|
        return view.actions[id] if view.actions.key?(id)
      end
      nil
    end

    def activate_action(id, click)
      if id.is_a?(Integer) && id >= FIRST_AUXILIARY_ACTION
        auxiliary_action(id)&.call
      else
        button_for(id)&.click(click)
      end
    end

    def encode_root(root, activated)
      @activated = activated
      @controls = ControlScope.new
      wire = encode(root)
      @controls.finish
      wire
    ensure
      @controls = nil
      @activated = nil
    end

    def register_button(kind, key, handler, retire: nil)
      id = @action_slots.register(kind, key, retire:)
      raise RangeError, "button id limit reached" if id >= FIRST_LIST_BUTTON

      @buttons[id] = handler
      id
    end

    def bind_shortcuts
      entries = []
      @commands.bind_to(entries, @disabled_shortcuts).transform_values do |index|
        entry = entries.fetch(index)
        register_button(:shortcut, entry, entry)
      end
    end

    def encode_visual_face(face)
      previous = @in_visual_face
      @in_visual_face = true
      encode(face)
    ensure
      @in_visual_face = previous
    end

    def encode_button(node, id, &encode_child)
      tooltip = encode_tooltip(node.tooltip, &encode_child)
      button = { style: node.style.pixels, kind: :button, label: node.label, disabled: node.disabled, tooltip:,
                 appearance: node.appearance && encode_visual_face(node.appearance), id:, **node.interaction,
                 **(node.disabled ? {} : grab(node.focus_key)) }
      button[:a11y] = accessible_button(node, id) if node.a11y
      if node.on_hover && !node.disabled
        button[:hover_id] = id >= FIRST_LIST_BUTTON ? id : @pointers.register(hover: node.on_hover)
      end
      button
    end

    def encode(node)
      case node
      when Accessible then encode_accessible(node)
      when TabGroup then { kind: :tab_group, tab_index: node.tab_index, child: encode(node.child) }
      when EventScope then encode_event_scope(node)
      when Interactive then encode_interactive(node)
      when Anchored, Deferred then encode_layer(node)
      when Div then encode_div(node)
      when Embedded then node.to_h.merge(kind: :native_view, id: (@native_view_id += 1))
      when WebPage then encode_web_page(node)
      when VirtualList then encode_list(node)
      when ContainerQuery then encode_container_query(node)
      when FileDrop then encode_file_drop(node)
      when Auxiliary then encode_auxiliary(node)
      when Draggable then encode_drag(node)
      when DropTarget then encode_target(node)
      when DockTab then encode_tab(node)
      when Spring, OpacitySequence, Motion then encode_transition(node)
      when Fade
        @fade_id += 1
        { kind: :fade, id: @fade_id, duration_ms: node.duration_ms, child: encode(node.child) }
      when Split then encode_split(node)
      when ScrollArea then encode_scroll(node.layout, node)
      when ScrollMarker then encode_scroll_marker(node)
      when Layout
        return encode_scroll(node) if %i[scroll scroll_x scroll_both].include?(node.kind)

        data = { style: node.style.pixels, kind: node.kind, gap: node.gap }
        if node.kind == :grid
          data[:columns] = node.columns
          data[:rows] = node.rows if node.rows
        end
        data.merge(children: node.children.map { |child| encode(child) })
      when ImageCache then encode_cache(node)
      when CachedImage
        { kind: :cached_image, style: node.style.pixels, width: node.pixels.width, height: node.pixels.height,
          bgra: node.pixels.bgra.unpack1("H*") }
      when Sprite then node.to_h.merge(kind: :sprite, id: (@sprite_id += 1))
      when Svg then encode_svg(node)
      when Video then encode_video(node)
      when Image, ImageBytes
        provider = defined?(ImageProvider) && node.cache.is_a?(ImageProvider)
        if node.is_a?(Image) && node.cache && !provider && !@lazy_visuals
          key = [:image, node.cache]
          raise ArgumentError, "duplicate image cache key: #{node.cache}" if @image_cache_keys.key?(key)
          @image_cache_keys[key] = true
        end
        image = node.to_h.compact.merge(kind: :image, style: node.style.pixels)
        image[:provider] = @image_stores.provider(image.delete(:cache)) if provider
        %i[loading fallback].each do |key|
          status = image[key]
          next unless status.is_a?(ImageStatus)

          image[key] = block_given? ? yield(status.layout) : encode(status.layout)
        end
        if node.is_a?(ImageBytes)
          image[:asset_key] = ImageAsset.new(node.bytes).key if provider
          image[:bytes] = node.bytes.unpack1("H*")
          image[:id] = @lazy_visuals ? lazy_image_id(path: node.bytes.hash) : (@gif_id += 1)
        elsif node.loading || node.fallback || node.cache || File.extname(node.path).casecmp?(".gif")
          image[:id] = @lazy_visuals ? lazy_image_id(image) : (@gif_id += 1)
        end
        image.delete(:path) if image[:failed]
        image
      when TextLayout
        encode_text_layout(node)
      when InteractiveText
        encode_interactive_text(node)
      when RichText
        { kind: :rich_text, mode: node.mode, style: node.style.pixels, size: node.size, spans: node.spans.map(&:to_h) }
      when Text
        if node.id && @lazy_visuals
          node = node.with(id: lazy_text_id(node.id))
        elsif node.id
          register_text(node.id, nil)
        end
        node.to_h.merge(kind: :text, style: node.style.pixels).compact
      when Input
        id = register_input(node)
        document = node.state if node.state.is_a?(Document)
        { kind: :input, content: node.state.value, placeholder: node.placeholder, multiline: node.multiline,
          visible_lines: node.visible_lines, line_numbers: node.line_numbers,
          document: !document.nil?, selection: document&.byte_selection, search_revision: document&.search_revision || 0,
          highlights: node.highlights, wrap: node.wrap, read_only: node.read_only, submit: !node.on_submit.nil?,
          style: node.style.pixels, id: id, **grab(node.focus_key) }
      when VirtualTable
        model = node.model
        @tables << node
        data = { kind: :virtual_table, id: @tables.size - 1, count: model.count, headers: model.headers, height: node.height }
        data[:generation] = @table_generation if node.selected || node.activation
        if node.selected
          data[:selected] = node.selected.value
          data[:focus_slot] = @focus_slots.register(:table, node.focus_key || node.selected)
        end
        data[:widths] = node.widths if node.widths
        data[:alignments] = node.alignments if node.alignments
        data[:show_header] = false unless node.show_header
        data
      when PixelSurface
        { kind: :surface, width: node.width, height: node.height, nv12: node.nv12.unpack1("H*"), fit: (node.fit unless node.fit == :contain), size: node.size }.compact
      when NativePixelSurface
        source = node.buffer
        { kind: :surface, width: source.width, height: source.height, native_buffer: source.__send__(:token),
          fit: (node.fit unless node.fit == :contain), size: node.size }.compact
      when CustomElement then encode_custom_element(node)
      when MeasuredCanvas then register_paint(node).merge(kind: :measured_canvas, style: node.style.pixels)
      when Canvas
        node.to_h.merge(kind: :canvas)
      when Button
        @controls.add(:button, node) do |key|
          # An action can reorder an otherwise indistinguishable group.
          id = register_button(:button, key, node, retire: key.count > 1 ? @activated : nil)
          encode_button(node, id)
        end
      else
        raise TypeError, "unknown UI node"
      end
    end
  end

  class Windows
    def initialize(app_id: nil, app_name: nil, on_reopen: nil)
      raise TypeError, "expected on_reopen proc" unless on_reopen.nil? || on_reopen.is_a?(Proc)

      @on_reopen = on_reopen
      @identity_options = { app_id:, app_name: }
      @pending = {}
      @active = {}
      @next_index = 0
      @openings = []
      @waiting_urls = []
      @launched = false
    end

    def window(**options, &block)
      raise ArgumentError, "window requires a block" unless block

      if @launched && !@reopening && !@active.each_value.any?(&:owns_callback?)
        raise RuntimeError, "open a window from an active callback in this group"
      end

      session = Session.new(**@identity_options, **options, &block)
      if @launched
        raise ArgumentError, "all windows must share a menu layout" unless [session.menus, session.dock] == @menus
        raise ArgumentError, "all windows must share an app identity" unless session.identity == @identity

        @openings << @next_index
      end
      @pending[@next_index] = session
      @next_index += 1
      nil
    end

    def frames
      raise ArgumentError, "expected at least one window" if @pending.empty?

      raise ArgumentError, "all windows must share a menu layout" if @pending.values.map { |s| [s.menus, s.dock] }.uniq.length > 1
      raise ArgumentError, "all windows must share an app identity" if @pending.values.map(&:identity).uniq.length > 1

      @identity = @pending.values.first.identity
      @menus = @pending.values.first.then { |session| [session.menus, session.dock] }
      @launched = true
      @pending.values.map(&:snapshot)
    end

    def take_openings
      indices, @openings = @openings, []
      indices.map { |index| [index, @pending.fetch(index).snapshot] }
    end

    def open(id, index)
      raise ArgumentError, "duplicate window" if @active.key?(id)

      session = @pending.delete(index) { raise KeyError, "unknown window" }
      @active[id] = session
      session.start
      started = true
      @waiting_urls = [] if !@waiting_urls.empty? && session.open_urls(@waiting_urls)
      session
    rescue Exception
      session.close if started
      @active.delete(id) if session && @active[id].equal?(session)
      raise
    end

    def fetch(id)
      @active.fetch(id)
    end

    # nil for a window that is closed.
    def find(id) = @active[id]

    def resize(id, width, height)
      @active[id]&.resize(width, height) || false
    end

    def activation(id, active)
      @active[id]&.activation(active) || false
    end

    def keystroke(id, key, flags, character = nil)
      @active[id]&.keystroke(key, flags, character) || false
    end

    def key_intercept(id, key, flags, character = nil)
      @active[id]&.key_intercept(key, flags, character) || false
    end

    def visibility(id, visible)
      @active[id]&.visibility(visible) || false
    end

    # Fonts belong to the application, so tell every window that asked.
    def missing_text(characters)
      characters = characters.map { |text| text.dup.freeze }.freeze
      @active.values.map { |session| session.missing_text(characters) }.any?
    end

    def appearance(id, mode)
      @active[id]&.appearance(mode) || false
    end

    # Let every window save, then report the first failure. When the system terminates
    # the process, nothing can raise it.
    def quit(terminating: true)
      failures = @active.values.filter_map do |session|
        session.system_event("quit")
        nil
      rescue Exception => error
        error
      end
      return if failures.empty?

      report(failures) if terminating && RUBY_PLATFORM.include?("darwin")
      raise failures.first
    end

    # AppKit ends the process before GPUI.run could raise.
    private def report(failures)
      failures.each { |error| $stderr.puts error.full_message(highlight: false) }
    rescue SystemCallError, IOError
      # Without a working error stream there is nowhere left to report.
      nil
    end

    def system_event(id, name)
      @active[id]&.system_event(name) || false
    end

    def open_urls(urls)
      return true if @active.each_value.any? { |session| session.open_urls(urls) }

      # A launch URL can arrive before the window that handles it is even declared.
      # Other programs send URLs, so keep only the first ones.
      @waiting_urls = (@waiting_urls + urls).first(256)
      reopen
    end

    # True lets the platform close at once; a queued close must run first.
    def close_request(id)
      session = @active[id]
      session.nil? || (session.close_request && !session.busy?)
    end

    # Whether every window lets the application end. The first refusal decides.
    def quit_request = @active.values.all?(&:quit_request)

    # Whether the application outlives its last window. Only macOS lets the user return.
    def close(id)
      @active.delete(id)&.close
      !@on_reopen.nil? && RUBY_PLATFORM.include?("darwin")
    end

    # Run on_reopen when no window is left or on its way.
    def reopen
      return false unless @on_reopen && @launched && @active.empty? && @pending.empty?

      @reopening = true
      @on_reopen.call
      !@openings.empty?
    ensure
      @reopening = false
    end

    def poll
      @active.filter_map do |id, session|
        update = session.poll
        [id, update] if update
      end
    end

    def busy?
      !@openings.empty? || @active.each_value.any?(&:busy?)
    end

    def shutdown
      @active.each_value(&:close)
      @active.clear
      @pending.each_value(&:close)
      @pending.clear
      @openings.clear
    end
  end

  def self.run(**options, &block)
    capture = Thread.current.thread_variable_get(:gpui_headless)
    return capture.call(options, block) if capture

    windows { |app| app.window(**options, &block) }
  end

  # On macOS, on_reopen keeps the application running without windows. It runs when the
  # user returns, for example from the dock, and opens a window.
  def self.windows(app_id: nil, app_name: nil, on_reopen: nil)
    raise ArgumentError, "windows requires a block" unless block_given?
    capture = Thread.current.thread_variable_get(:gpui_headless)
    if capture
      raise ArgumentError, "windows unavailable in headless mode" unless capture.respond_to?(:capture)

      return capture.capture(app_id:, app_name:) { |group| yield group }
    end
    raise ThreadError, "run requires main thread" unless Thread.current == Thread.main
    raise RuntimeError, "already running" if @windows

    @windows = Windows.new(app_id:, app_name:, on_reopen:)
    begin
      yield @windows
      frames = @windows.frames
      Checkout.load_native
      native_run(frames)
    rescue RuntimeError => error
      raise @callback_error || error
    ensure
      @windows.shutdown
      @callback_error = nil
      @windows = nil
    end
  end

  def self.dispatch_open(id, index)
    @windows.open(id, index)
    nil
  rescue Exception => error
    @callback_error ||= error
    raise
  end

  def self.dispatch_tick
    [@windows.poll, @windows.effects, @windows.take_openings, @windows.busy?]
  rescue Exception => error
    @callback_error ||= error
    raise
  end

  def self.dispatch_close(id)
    @windows.close(id)
  end
  private_class_method :dispatch_open, :dispatch_close, :dispatch_tick

  def self.dispatch_viewport(id, width, height)
    @windows.resize(id, width, height)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_viewport

  def self.dispatch_activation(id, active)
    @windows.activation(id, active)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_activation

  def self.dispatch_system_event(id, name)
    @windows.system_event(id, name)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_system_event

  def self.dispatch_quit(terminating = true)
    @windows.quit(terminating:)
    nil
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_quit

  def self.dispatch_keystroke(id, key, flags, character)
    @windows.keystroke(id, key, flags, character)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_keystroke

  def self.dispatch_key_intercept(id, key, flags, character)
    @windows.key_intercept(id, key, flags, character)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_key_intercept

  def self.dispatch_visibility(id, visible)
    @windows.visibility(id, visible)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_visibility

  def self.dispatch_missing_text(characters)
    @windows.missing_text(characters)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_missing_text

  def self.dispatch_appearance(id, mode)
    @windows.appearance(id, mode)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_appearance

  def self.dispatch_reopen
    @windows.reopen
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_reopen

  def self.dispatch_open_urls(urls)
    @windows.open_urls(urls)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_open_urls

  def self.dispatch_close_request(id)
    @windows.close_request(id)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_close_request

  def self.dispatch_quit_request
    @windows.quit_request
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_quit_request

  def self.validate(**options, &block)
    raise ArgumentError, "validate unavailable in headless mode" if Thread.current.thread_variable_get(:gpui_headless)
    raise ArgumentError, "validate requires a block" unless block

    Checkout.load_native
    native_validate(Session.new(**options, &block).snapshot)
  end

  def self.app(**options, &block)
    run(**options, &block)
  end

  def self.dispatch_row_selection(window, id, generation, index, activate = true)
    @windows.fetch(window).select_row(id, generation, index, activate)
  rescue Exception => error # Preserve the original callback failure across the native loop.
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_row_selection

  def self.dispatch_rows(window, id, first, limit)
    @windows.fetch(window).rows(id, first, limit)
  rescue Exception => error # Preserve the original reader error until the window exits.
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_rows

  def self.dispatch_click(window, id, click_count = 1, flags = 0, key = nil, place = nil, first_focus = false)
    @windows.fetch(window).update(id, ClickEvent.from(click_count, flags, key, place, first_focus))
  rescue Exception => error # Preserve the Ruby exception across the native loop.
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_click
end
