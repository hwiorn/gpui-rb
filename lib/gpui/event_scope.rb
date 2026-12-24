# frozen_string_literal: true

module GPUI
  class ScopeAction
    attr_reader :name, :payload

    def initialize(name, payload: {})
      raise TypeError, "expected a symbol action name" unless name.is_a?(Symbol)
      unless /\A[a-z][a-z0-9_]{0,63}\z/.match?(name.to_s) && !%i[next_control previous_control].include?(name)
        raise ArgumentError, "invalid or reserved action name"
      end
      raise TypeError, "expected a payload object" unless payload.instance_of?(Hash)

      @name = name
      @payload = snapshot(payload, 0, [4096, 65_536])
      freeze
    end

    def to_h
      { name:, payload: }.freeze
    end

    private def snapshot(value, depth, budget)
      budget[0] -= 1
      raise ArgumentError, "action payload too deep or large" if depth > 16 || budget[0].negative?

      case value
      when Hash
        result = {}
        value.each do |key, item|
          raise TypeError, "expected string payload keys" unless key.is_a?(String)

          name = snapshot(key, depth + 1, budget)
          raise ArgumentError, "duplicate payload key" if result.key?(name)

          result[name] = snapshot(item, depth + 1, budget)
        end
        result.freeze
      when Array
        raise ArgumentError, "action array too large" if value.size > budget[0]

        value.map { |item| snapshot(item, depth + 1, budget) }.freeze
      when String
        budget[1] -= value.bytesize
        raise ArgumentError, "action payload too large" if budget[1].negative?

        text = String.new(value).force_encoding(Encoding::UTF_8)
        raise ArgumentError, "invalid action UTF-8" unless text.valid_encoding?

        text.freeze
      when Float
        raise ArgumentError, "expected finite number" unless value.finite?

        value
      when Integer
        raise ArgumentError, "expected signed 64-bit integer" if value.bit_length > 63

        value
      when true, false, nil then value
      else raise TypeError, "unsupported action payload"
      end
    end
  end

  class Desktop
    def dispatch_action(action)
      raise TypeError, "expected ScopeAction" unless action.instance_of?(ScopeAction)

      enqueue(:dispatch_action, action: action.to_h)
    end
  end

  EventScope = Data.define(:key, :options, :handler, :child) do
    def self.debug_selectors?
      GPUI.respond_to?(:native_debug_selectors) && GPUI.native_debug_selectors
    end
  end
  class RoutedEvent
    attr_reader :kind, :phase, :x, :y, :button, :delta_x, :delta_y, :key, :repeat, :shift, :alt, :control,
                :platform, :capslock, :pressure, :stage, :progress, :delta, :action, :payload, :response,
                :click_count, :first_mouse, :character, :function

    def initialize(kind, phase, data)
      @kind, @phase = kind, phase
      @x, @y, @button = data["x"], data["y"], data["button"]&.to_sym
      @delta_x, @delta_y = data["delta_x"], data["delta_y"]
      @key, @repeat, @capslock = data["key"], data.fetch("repeat", false), data.fetch("capslock", false)
      @click_count, @first_mouse = data.fetch("click_count", 0), data.fetch("first_mouse", false)
      @pressure, @stage = data["pressure"], data["stage"]&.to_sym
      @progress, @delta, @action = data["progress"], data["delta"], data["action"]&.to_sym
      @payload = data.fetch("payload", {}.freeze)
      flags = data.fetch("flags", 0)
      @shift, @alt, @control, @platform, @function = [1, 2, 4, 8, 16].map { |bit| flags.anybits?(bit) }
      @character = data["character"]
      @response = 0
    end

    def stop_propagation
      @response |= 1
    end

    def prevent_default
      @response |= 2
    end
  end

  class Builder
    CAPTURE_EVENTS = %i[press release press_out release_out key_down key_up pressure pinch action].freeze
    BUBBLE_EVENTS = %i[press release move wheel exit key_down key_up modifiers pressure pinch back action
                       focus_in focus_out].freeze
    KEY_MODIFIERS = %w[ctrl alt shift cmd].freeze
    NAMED_KEYS = [*%w[enter escape space backspace delete insert up down left right home end pageup pagedown back forward copy paste], *(1..35).map { |n| "f#{n}" }].freeze
    private_constant :CAPTURE_EVENTS, :BUBBLE_EVENTS, :KEY_MODIFIERS, :NAMED_KEYS

    def event_scope(key:, on_event:, capture: [], bubble: [], button: nil, focusable: false,
                    key_context: nil, in_focus: nil, hit_test: :normal, bindings: {}, actions: nil, debug_selector: nil,
                    window_control_area: nil, style: nil, &block)
      key = normalize_focus_key(key)
      raise ArgumentError, "expected a stable scope key" if key.nil?
      raise TypeError, "expected event callback" unless on_event.is_a?(Proc)
      raise TypeError, "expected boolean focusable" unless [true, false].include?(focusable)
      raise ArgumentError, "invalid hit test" unless %i[normal occlude except_scroll].include?(hit_test)
      raise ArgumentError, "invalid button" unless button.nil? || %i[left right middle back forward].include?(button)
      unless window_control_area.nil? || %i[drag close max min].include?(window_control_area)
        raise ArgumentError, "invalid window control area"
      end
      unless debug_selector.nil? || (debug_selector.is_a?(String) && !debug_selector.empty? &&
                                     debug_selector.valid_encoding? && !debug_selector.include?("\0"))
        raise ArgumentError, "expected nonempty debug selector"
      end
      [key_context].compact.each do |name|
        raise ArgumentError, "invalid event identifier" unless name.is_a?(String) && /\A[A-Za-z][\w-]{0,127}\z/.match?(name)
      end
      [[capture, CAPTURE_EVENTS], [bubble, BUBBLE_EVENTS]].each do |events, supported|
        unless events.is_a?(Array) && events.uniq == events && (events - supported).empty?
          raise ArgumentError, "unsupported or duplicate event"
        end
      end
      raise ArgumentError, "expected at least one event" if capture.empty? && bubble.empty?
      raise ArgumentError, "focus events require focusable: true" if !focusable && bubble.intersect?(%i[focus_in focus_out])
      raise TypeError, "expected bindings hash" unless bindings.is_a?(Hash)

      unless actions.nil? || (actions.is_a?(Array) && !actions.empty? &&
             actions.all? { |item| item.instance_of?(ScopeAction) || item.is_a?(Symbol) })
        raise ArgumentError, "expected action names or exact ScopeAction filters"
      end
      shortcuts = bindings.to_h do |stroke, name|
        unless stroke.is_a?(String) &&
               (name.instance_of?(ScopeAction) || (name.is_a?(String) && /\A[a-z][a-z0-9_]{0,63}\z/.match?(name) && !%w[next_control previous_control].include?(name)))
          raise ArgumentError, "invalid key or action name"
        end
        [normalize_strokes(stroke), name.instance_of?(ScopeAction) ? name.to_h : name.dup.freeze]
      end
      raise ArgumentError, "two bindings use the same keys" unless shortcuts.length == bindings.length
      shortcuts.keys.permutation(2) do |short, long|
        raise ArgumentError, "#{short} would hide #{long}" if long.start_with?("#{short} ")
      end
      options = { actions: actions&.dup&.freeze, capture: capture.dup.freeze, bubble: bubble.dup.freeze, button:, focusable:, hit_test:,
                  key_context: key_context&.dup&.freeze, in_focus: Style.new(color: in_focus).rgb_pixels[:color],
                  debug_selector: debug_selector&.dup&.freeze, window_control_area:, bindings: shortcuts.freeze }
      child = Builder.layout(:column, 0, @button_style, Style.new.merge(style), &block)
      append(EventScope.new(key, options.freeze, on_event, child))
    end

    # One to four strokes, such as enter, ctrl-k or ctrl-k ctrl-s, with modifiers in one order.
    private def normalize_strokes(text)
      strokes = text.split(/ /, -1)
      raise ArgumentError, "expected one to four strokes" unless strokes.length.between?(1, 4)

      strokes.map do |stroke|
        # The last part is the key, which can itself be a dash.
        *modifiers, key = stroke.end_with?("--") && stroke != "--" ? [*stroke.delete_suffix("--").split("-", -1), "-"] : (stroke == "-" ? ["-"] : stroke.split("-", -1))
        unless modifiers.uniq == modifiers && (modifiers - KEY_MODIFIERS).empty? && (NAMED_KEYS.include?(key) || /\A[!-@\[-~]\z/.match?(key.to_s))
          raise ArgumentError, "unknown key #{stroke.inspect}: use ctrl, alt, shift or cmd and one lowercase key"
        end
        if modifiers.include?("shift") && /\A[^a-z]\z/.match?(key)
          raise ArgumentError, "write the character shift produces instead of #{stroke.inspect}"
        end

        [*(KEY_MODIFIERS & modifiers), key].join("-")
      end.join(" ").freeze
    end
  end

  class Session
    def route_event(id, phase, kind, payload)
      return 0 if @desktop.closed?

      node = @event_scopes[id]
      return 0 unless node

      phase, kind = phase.to_sym, kind.to_sym
      return 0 unless %i[capture bubble].include?(phase) && node.options.fetch(phase).include?(kind)

      event = RoutedEvent.new(kind, phase, JSON.parse(payload, freeze: true))
      if kind == :action && (actions = node.options[:actions])
        return 0 unless actions.any? do |entry|
          entry == event.action || (entry.is_a?(ScopeAction) && entry.name == event.action && entry.payload.eql?(event.payload))
        end
      end
      filter = node.options[:button]
      return 0 if filter && event.button && filter != event.button

      in_window { node.handler.call(event) }
      # Let the current native dispatch finish before rebuilding its ancestors.
      @dirty = true
      event.response
    end

    private def encode_event_scope(node)
      raise ArgumentError, "duplicate event scope key" if @event_keys.key?(node.key)

      @event_keys[node.key] = true
      id = @focus_slots.register(:event_scope, node.key)
      @event_scopes[id] = node
      node.options.except(:actions).merge(kind: :event_scope, id:, child: encode(node.child),
                                          **(node.options[:focusable] ? grab(node.key) : {}))
    end
  end

  def self.dispatch_scoped_event(route, id, phase, kind, payload)
    @windows.fetch(route).route_event(id, phase, kind, payload)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_scoped_event
end
