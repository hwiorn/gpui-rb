# frozen_string_literal: true

require_relative "gpui/style"
require_relative "gpui/tooltip"

module GPUI
  Fade = Data.define(:duration_ms, :child)
  Layout = Data.define(:kind, :gap, :children, :style, :columns, :rows) do
    def initialize(kind:, gap:, children:, style:, columns:, rows: nil)
      super(kind:, gap:, children:, style:, columns:, rows:)
    end
  end
  Text = Data.define(:content, :size, :weight, :style, :id, :accessible, :inherit_size)
  Button = Data.define(:label, :action, :style, :appearance, :disabled, :tooltip, :interaction, :on_hover, :a11y, :focus_owner) do
    def focus_key
      focus_owner unless focus_owner.is_a?(BoundFocus)
    end

    def click(event = nil)
      ClickEvent.deliver(action, event) unless disabled
    end
  end

  class Builder
    DEFAULT_TEXT_SIZE = Object.new.freeze
    private_constant :DEFAULT_TEXT_SIZE

    def initialize(button_style)
      @button_style = button_style
      @children = []
    end

    def fade(duration_ms: 200, &block)
      raise TypeError, "expected Integer duration_ms" unless duration_ms.is_a?(Integer)
      raise ArgumentError, "duration_ms must be 1..60000" unless duration_ms.between?(1, 60_000)

      child = Builder.layout(:column, 0, @button_style, Style.new, &block)
      append(Fade.new(duration_ms, child))
    end

    def column(gap: 0, style: nil, &block)
      append(Builder.layout(:column, gap, @button_style, Style.new.merge(style), &block))
    end

    def row(gap: 0, style: nil, &block)
      append(Builder.layout(:row, gap, @button_style, Style.new.merge(style), &block))
    end

    def text(content, size: DEFAULT_TEXT_SIZE, weight: :normal, style: nil, id: nil, accessible: !id.nil?)
      inherit_size = size.equal?(DEFAULT_TEXT_SIZE)
      size = 14 if inherit_size
      raise TypeError, "expected String" unless content.is_a?(String)
      raise TypeError, "expected Integer size" unless size.is_a?(Integer)
      raise ArgumentError, "size must be positive" unless size.positive?
      GPUI.send(:font_weight, weight)

      raise ArgumentError, "accessible text requires an explicit id" unless accessible == !id.nil?
      key = id.nil? ? nil : TextLayout.key(id)
      append(Text.new(content.dup.freeze, size, weight, Style.new.merge(style), key, accessible, inherit_size))
    end

    def button(label, style: nil, appearance: nil, disabled: false, tooltip: nil, tab_index: nil, tab_stop: true,
               focus: nil, focus_visible: nil, focus_key: nil, active: nil, in_focus: nil,
               group_active: nil, hover_mode: nil, on_hover: nil, a11y: nil, &action)
      raise TypeError, "expected String" unless label.is_a?(String)
      raise ArgumentError, "button requires a callback" unless action

      raise TypeError, "expected boolean disabled" unless [true, false].include?(disabled)
      unless tooltip.nil? || tooltip.is_a?(Tooltip)
        raise TypeError, "expected String tooltip" unless tooltip.is_a?(String)

        tooltip = tooltip.dup.force_encoding(Encoding::UTF_8).freeze
        raise ArgumentError, "invalid tooltip" unless tooltip.valid_encoding? && !tooltip.strip.empty? && !tooltip.include?("\0")
      end

      raise TypeError, "expected boolean tab_stop" unless [true, false].include?(tab_stop)
      if !tab_index.nil? && !(tab_index.is_a?(Integer) && tab_index.between?(0, 65_535))
        raise ArgumentError, "invalid tab_index"
      end
      raise TypeError, "expected Accessibility" unless a11y.nil? || a11y.is_a?(Accessibility)
      disabled = true if a11y&.metadata&.fetch(:disabled, false)
      raise TypeError, "expected a hover callback" unless on_hover.nil? || on_hover.is_a?(Proc)

      interaction = { focus:, focus_visible:, active:, in_focus: }.compact.transform_values do |value|
        raise ArgumentError, "expected #RRGGBB" unless value.is_a?(String) && /\A#[\da-fA-F]{6}\z/.match?(value)

        value[1..].hex
      end
      button_hover_options(interaction, group_active, hover_mode, on_hover)
      interaction[:tab_index] = tab_index if tab_index
      interaction[:tab_stop] = false unless tab_stop

      unless appearance.nil?
        raise TypeError, "expected an appearance proc" unless appearance.is_a?(Proc)
        face = Builder.layout(:column, 0, @button_style, Style.new, &appearance)
        validate_face(face)
      end
      append(Button.new(label.dup.freeze, action, @button_style.merge(style), face, disabled, tooltip,
                        interaction.freeze, on_hover, a11y, normalize_focus_key(focus_key)))
    end

    def self.layout(kind, gap, button_style, style, columns: nil, rows: nil)
      raise TypeError, "expected Integer gap" unless gap.is_a?(Integer)
      raise ArgumentError, "gap cannot be negative" if gap.negative?
      raise ArgumentError, "layout requires a block" unless block_given?

      builder = new(button_style)
      yield builder
      Layout.new(kind, gap, builder.children.freeze, style, columns, rows)
    end

    attr_reader :children

    private

    def validate_face(node)
      case node
      when Div
        raise ArgumentError, "visual content cannot contain controls" if node.on_click || node.active || (node.tooltip.is_a?(Tooltip) && node.tooltip.hoverable)
        node.children.each { |child| validate_face(child) }
      when Layout then node.children.each { |child| validate_face(child) }
      when Spring, OpacitySequence, Motion then validate_face(node.child)
      when Image, ImageBytes
        [node.loading, node.fallback].each { |status| validate_face(status.layout) if status.is_a?(ImageStatus) }
      when Text, RichText, Canvas, MeasuredCanvas, PixelSurface, NativePixelSurface, CachedImage, Svg, Sprite then nil
      else raise ArgumentError, "visual content cannot contain controls"
      end
    end

    def append(node)
      @children << node
      node
    end
  end

  def self.state(value, key: nil)
    return @reload.state(value, key) if @reload && !key.nil?

    State.new(value)
  end

  def self.build(theme: :plain, density: :normal, &block)
    root, button = Theme.resolve(theme, density)
    Builder.layout(:root, 0, button, root, &block)
  end
end

require_relative "gpui/layout"
require_relative "gpui/scroll_handle"
require_relative "gpui/session"
require_relative "gpui/accessibility"
require_relative "gpui/lists"
require_relative "gpui/container_query"
require_relative "gpui/reactive"
require_relative "gpui/controls"
require_relative "gpui/drawing"
require_relative "gpui/drawing_hooks"
require_relative "gpui/custom_element"
require_relative "gpui/pixel_surface"
require_relative "gpui/input"
require_relative "gpui/commands"
require_relative "gpui/menu"
require_relative "gpui/image"
require_relative "gpui/gallery"
require_relative "gpui/image_cache"
require_relative "gpui/svg"
require_relative "gpui/sprite"
require_relative "gpui/transition"
require_relative "gpui/motion"
require_relative "gpui/rich_text"
require_relative "gpui/text_layout"
require_relative "gpui/interactive_text"
require_relative "gpui/dock"
require_relative "gpui/tasks"
require_relative "gpui/drag"
require_relative "gpui/interactive"
require_relative "gpui/event_scope"
require_relative "gpui/layers"
require_relative "gpui/div"
require_relative "gpui/window_features"
require_relative "gpui/slider"
require_relative "gpui/file_drop"
require_relative "gpui/desktop"
require_relative "gpui/web_view"
require_relative "gpui/video"
require_relative "gpui/picker"
require_relative "gpui/navigation"
require_relative "gpui/data_grid"
require_relative "gpui/plot"
require_relative "gpui/regular_file"
require_relative "gpui/document"
require_relative "gpui/form"
require_relative "gpui/calendar"
require_relative "gpui/history"
require_relative "gpui/json_store"
