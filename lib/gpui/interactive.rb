# frozen_string_literal: true

require_relative "focus_keys"

module GPUI
  PointerEvent = Data.define(:kind, :x, :y, :delta_x, :delta_y, :button, :shift, :alt, :control, :platform,
                             :click_count, :first_mouse, :stage) do
    def initialize(click_count: 0, first_mouse: false, stage: nil, **event)
      super
    end
  end
  PressureEvent = Data.define(:pressure, :stage)
  KeyEvent = Data.define(:kind, :key, :shift, :alt, :control, :platform, :repeat, :character, :function) do
    def initialize(character: nil, function: false, **event)
      super
    end
  end
  ClickEvent = Data.define(:click_count, :shift, :alt, :control, :platform, :keyboard, :x, :y, :key, :first_focus) do
    def initialize(click_count: 1, shift: false, alt: false, control: false, platform: false, x: nil, y: nil, first_focus: false, **cause)
      unknown = cause.keys - %i[key keyboard]
      raise ArgumentError, "unknown keyword: #{unknown.first.inspect}" unless unknown.empty?

      key = cause.fetch(:key) { cause[:keyboard] ? :enter : nil }
      keyboard = cause.fetch(:keyboard, !key.nil?)
      raise ArgumentError, "expected :enter or :space key" unless [nil, :enter, :space].include?(key)
      raise ArgumentError, "keyboard and key disagree" unless keyboard == !key.nil?

      super(click_count:, shift:, alt:, control:, platform:, x:, y:, first_focus:, key:, keyboard:)
    end

    def self.from(click_count, flags, key, place, first_focus)
      x, y = place
      new(click_count:, shift: flags.anybits?(1), alt: flags.anybits?(2), control: flags.anybits?(4),
          platform: flags.anybits?(8), x:, y:, key: key&.to_sym, first_focus:)
    end

    # Only a block that requires an argument gets the event, so older blocks see no change.
    def self.deliver(action, event)
      [0, -1].include?(action.arity) ? action.call : action.call(event || new)
    end
  end
  Interactive = Data.define(:handlers, :child, :focus_key, :source, :capture)

  class Builder
    def interactive(on_press: nil, on_release: nil, on_release_out: nil, on_move: nil, on_wheel: nil, on_pressure: nil,
                    on_key_down: nil, on_key_up: nil, focus_key: nil, capture: false, style: nil, &block)
      handlers = { press: on_press, release: on_release, release_out: on_release_out,
                   move: on_move, wheel: on_wheel, pressure: on_pressure,
                   key_down: on_key_down, key_up: on_key_up }.compact
      raise ArgumentError, "expected an interaction callback" if handlers.empty?
      raise TypeError, "expected interaction callbacks" unless handlers.values.all?(Proc)

      raise TypeError, "expected boolean capture" unless [true, false].include?(capture)
      if capture && (on_release_out || !(on_move || on_release))
        raise ArgumentError, "capture needs on_move or on_release and replaces on_release_out"
      end

      key = normalize_focus_key(focus_key)
      child = Builder.layout(:column, 0, @button_style, Style.new.merge(style), &block)
      validate_card_child(child)
      append(Interactive.new(handlers.freeze, child, key, block.source_location, capture))
    end
  end

  class Builder
    include FocusKeys
  end

  class Session
    include FocusKeys

    def hover(id, entered)
      callback = id >= FIRST_LIST_BUTTON ? button_for(id)&.on_hover : @pointers[id]&.fetch(:hover, nil)
      return unless callback

      in_window { callback.call(entered) }
      interaction_update
    end

    def pressure(id, amount, stage)
      callback = pointer_handlers(id)&.fetch(:pressure, nil)
      return unless callback

      in_window { callback.call(PressureEvent.new(amount, stage)) }
      interaction_update
    end

    def key(id, kind, key, flags = 0, repeat = false, character = nil)
      kind = kind.to_sym
      return unless %i[key_down key_up].include?(kind)
      return if key == "tab"

      callback = pointer_handlers(id)&.fetch(kind, nil)
      return unless callback

      event = KeyEvent.new(kind, key.dup.freeze, flags.anybits?(1), flags.anybits?(2),
                           flags.anybits?(4), flags.anybits?(8), repeat, character&.dup&.freeze, flags.anybits?(16))
      in_window { callback.call(event) }
      interaction_update
    end

    def pointer(id, kind, coords, button, flags, click_count = 0, first_mouse = false, stage = nil)
      handlers = pointer_handlers(id)
      return unless handlers

      kind = kind.to_sym
      button = button&.to_sym
      if button && (slot = handlers[:press_owner])
        @pressed ||= {}
        case kind
        when :press
          @pressed[button] = slot
        when :release_out
          return unless @pressed[button] == slot

          @pressed.delete(button)
        when :release
          @pressed.delete(button) if @pressed[button] == slot
        end
      elsif kind == :release_out
        return
      end
      callback = handlers[kind]
      return unless callback

      event = PointerEvent.new(kind, *coords, button, flags.anybits?(1), flags.anybits?(2),
                               flags.anybits?(4), flags.anybits?(8), click_count, first_mouse, stage&.to_sym)
      in_window { callback.call(event) }
      # A notice changes the frame even when the callback writes no State.
      return if kind == :move && !@dirty && @desktop.notice == @frame[:notice]

      # A handled capture must suppress the bubble even if no pixels changed.
      kind == :release_out ? update(nil) : interaction_update
    end

    private def interaction_update
      change = update(nil)
      change unless change == '{"patch":[]}' && @row_dependencies.empty?
    end

    PressTarget = Data.define(:focus_key, :render)
    private_constant :PressTarget

    private def encode_interactive(node)
      release_out = node.handlers[:release_out]
      return encode_surface(node) unless release_out

      # A keyed surface may change its handler after a press. Unkeyed owners
      # still need the callback source and sibling count to stay unambiguous.
      @controls.add(:press_owner, PressTarget.new(node.focus_key, release_out)) do |key|
        encode_surface(node, @focus_slots.register(:press_owner, node.focus_key || key))
      end
    end

    private def encode_surface(node, owner = nil, child: nil, slot: nil)
      handlers = node.handlers
      events = handlers.keys
      if owner
        handlers = handlers.merge(press_owner: owner).freeze
        events |= %i[press release]
      end
      id = register_pointer(handlers)
      surface = { kind: :interactive, id:, events:, child: card_child(child || encode_visual_face(node.child)) }
      # Callbacks may change while a button is held, so the content block identifies a press owner.
      owner_key = node.focus_key || node.source
      surface[:press_slot] = if @lazy_visuals
                               lazy_visual_id(:press_surface, owner_key)
                             else
                               @focus_slots.register(:press_surface, owner_key)
                             end
      # A pointer-only sibling may acquire keyboard handlers on the next frame.
      slot ||= @focus_slots.register(:surface, node.focus_key)
      if node.handlers.key?(:key_down) || node.handlers.key?(:key_up)
        surface[:focus_slot] = slot
        surface.merge!(grab(node.focus_key))
      end
      surface[:capture] = true if node.capture
      surface
    end
  end

  def self.dispatch_hover(route, id, entered)
    @windows.fetch(route).hover(id, entered)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_hover

  def self.dispatch_pressure(route, id, amount, stage)
    @windows.fetch(route).pressure(id, amount, stage)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_pressure

  def self.dispatch_key(route, id, kind, key, flags, repeat, character)
    @windows.fetch(route).key(id, kind, key, flags, repeat, character)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_key

  def self.dispatch_pointer(route, id, kind, coords, button, flags, click_count, first_mouse, stage)
    @windows.fetch(route).pointer(id, kind, coords, button, flags, click_count, first_mouse, stage)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_pointer
end
