# frozen_string_literal: true

module GPUI
  class Tooltip
    attr_reader :description, :hoverable, :delay_ms, :child

    def initialize(description:, hoverable: false, delay_ms: nil, gap: 0, style: nil, &block)
      raise TypeError, "expected String description" unless description.is_a?(String)
      @description = description.dup.force_encoding(Encoding::UTF_8).freeze
      if @description.bytesize > 4096 || !@description.valid_encoding? || @description.match?(/\A[[:space:]]*\z|[[:cntrl:]]/)
        raise ArgumentError, "invalid tooltip description"
      end
      raise TypeError, "expected boolean hoverable" unless [true, false].include?(hoverable)
      unless delay_ms.nil? || (delay_ms.is_a?(Integer) && delay_ms.between?(0, 60_000))
        raise ArgumentError, "delay_ms must be 0..60000"
      end

      @hoverable = hoverable
      @delay_ms = delay_ms
      @child = Builder.layout(:column, gap, Style.new, Style.new.merge(style), &block)
      raise ArgumentError, "expected nonempty tooltip" if @child.children.empty?

      validate_content(@child) unless @hoverable
      freeze
    end

    private def validate_content(node, depth = 0, budget = 4096)
      raise ArgumentError, "passive tooltip exceeds 32 levels or 4096 nodes" if depth >= 32 || budget.zero?

      budget -= 1
      case node
      when Layout
        unless %i[row column grid center].include?(node.kind) && !node.children.empty?
          raise ArgumentError, "expected nonempty passive layout"
        end
        node.children.each { |child| budget = validate_content(child, depth + 1, budget) }
      when Image, ImageBytes
        [node.loading, node.fallback].each do |status|
          budget = validate_content(status.layout, depth + 1, budget) if status.is_a?(ImageStatus)
        end
      when Text, RichText, Canvas, Svg, PixelSurface, NativePixelSurface, CachedImage then nil
      else raise ArgumentError, "interactive content requires hoverable: true"
      end
      budget
    end
  end

  def self.tooltip(**options, &block)
    Tooltip.new(**options, &block)
  end

  class Session
    private def encode_tooltip(tooltip)
      return tooltip unless tooltip.is_a?(Tooltip)

      child = block_given? ? yield(tooltip.child) : encode(tooltip.child)
      { description: tooltip.description, hoverable: tooltip.hoverable, delay_ms: tooltip.delay_ms, child: }
    end
  end

  class Builder
    private def button_hover_options(interaction, group_active, hover_mode, on_hover)
      unless hover_mode.nil?
        raise ArgumentError, "hover_mode requires on_hover" unless on_hover
        raise ArgumentError, "invalid hover_mode" unless %i[modality independent].include?(hover_mode)

        interaction[:hover_mode] = hover_mode
      end
      return if group_active.nil?

      unless group_active.is_a?(Array) && group_active.size == 2 && group_active.first.is_a?(String)
        raise ArgumentError, "group_active requires [group name, color]"
      end
      name, color = group_active
      raise ArgumentError, "expected #RRGGBB" unless color.is_a?(String) && /\A#[\da-fA-F]{6}\z/.match?(color)

      interaction[:group_active] = [div_label(:group, name, 128), color[1..].hex].freeze
    end
  end
end
