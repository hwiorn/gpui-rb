# frozen_string_literal: true

module GPUI
  Div = Data.define(:display, :gap, :style, :group, :group_hover, :tooltip, :on_click, :children,
                    :prepaint_order, :on_children_prepainted, :image_cache, :columns, :rows, :active)

  class Builder
    def div(display: :block, gap: 0, style: nil, group: nil, group_hover: nil, tooltip: nil, on_click: nil, active: nil,
            prepaint_order: nil, on_children_prepainted: nil, image_cache: nil, columns: nil, rows: nil)
      [prepaint_order, on_children_prepainted].compact.each do |hook|
        raise TypeError, "expected a prepaint callback" unless Proc === hook
      end
      image_cache = image_cache.to_s if image_cache.is_a?(Symbol)
      image_cache = div_label(:image_cache, image_cache, 128) unless image_cache.is_a?(ImageProvider)
      raise ArgumentError, "expected :block, :row, :column or :grid" unless %i[block row column grid].include?(display)
      if display == :grid
        columns = 1 if columns.nil?
        validate_grid_tracks(columns, rows)
      elsif !columns.nil? || !rows.nil?
        raise ArgumentError, "columns and rows require display: :grid"
      end
      raise TypeError, "expected Integer gap" unless gap.is_a?(Integer)
      raise ArgumentError, "gap must be 0..65535" unless gap.between?(0, 65_535)
      raise ArgumentError, "gap requires :row, :column or :grid" if display == :block && !gap.zero?
      raise TypeError, "expected a click callback" unless on_click.nil? || on_click.is_a?(Proc)

      group = div_label(:group, group, 128)
      group_hover = div_label(:group_hover, group_hover, 128)
      tooltip = div_label(:tooltip, tooltip, 4096) unless tooltip.is_a?(Tooltip)
      unless active.nil?
        raise ArgumentError, "expected #RRGGBB" unless active.is_a?(String) && /\A#[\da-fA-F]{6}\z/.match?(active)
        active = active.dup.freeze
      end
      style = Style.new.merge(style)
      raise ArgumentError, "group_hover requires a hover color" if group_hover && !style.hover

      builder = Builder.new(@button_style)
      yield builder if block_given?
      children = builder.children.freeze
      children.each { |child| validate_card_child(child) } if on_click
      append(Div.new(display, gap, style, group, group_hover, tooltip, on_click, children,
                     prepaint_order, on_children_prepainted, image_cache, columns, rows, active))
    end

    private def validate_card_child(node)
      case node
      when Button, Input, Interactive then nil
      when Layout, Div then node.children.each { |child| validate_card_child(child) }
      else validate_face(node)
      end
    end

    private def div_label(key, value, limit)
      return if value.nil?
      raise TypeError, "expected String #{key}" unless value.is_a?(String)

      text = value.dup.force_encoding(Encoding::UTF_8).freeze
      if text.bytesize > limit || !text.valid_encoding? || text.match?(/\A[[:space:]]*\z|[[:cntrl:]]/)
        raise ArgumentError, "invalid #{key}"
      end
      text
    end
  end

  class Session
    def div_click(id, click = nil)
      callback = pointer_handlers(id)&.fetch(:div_click, nil)
      return unless callback

      in_window { ClickEvent.deliver(callback, click) }
      interaction_update
    end

    # Mark only real descendants of pointer owners. Standalone buttons keep
    # their normal bubbling behavior inside general-purpose event scopes.
    private def card_child(wire)
      case wire[:kind]
      when :button, :input then wire[:card_child] = true
      when :div
        wire[:card_child] = true if wire[:click]
        wire[:children].each { |item| card_child(item) }
      when :row, :column, :center, :grid, :scroll, :scroll_x, :scroll_both
        wire[:children].each { |item| card_child(item) }
      end
      wire
    end

    private def encode_div(node, &encode_child)
      if node.tooltip || node.on_click || node.active
        id = @lazy_visuals ? lazy_visual_id(:div) : @focus_slots.register(:div, nil)
      end
      click = register_pointer(div_click: node.on_click) if node.on_click
      extra = {}
      if node.display == :grid
        extra[:columns] = node.columns
        extra[:rows] = node.rows if node.rows
      end
      extra[:active] = node.active[1..].hex if node.active
      if node.image_cache.is_a?(ImageProvider)
        extra[:provider] = @image_stores.provider(node.image_cache)
      elsif node.image_cache && @lazy_visuals
        token = @lazy_visuals.view.visual(@lazy_visuals.row, :div_cache, node.image_cache, 0) { |old| old || next_list_token }
        extra[:image_cache] = "lazy-div:#{token}"
      elsif node.image_cache
        raise ArgumentError, "duplicate image cache key" if @image_cache_keys.key?(node.image_cache)

        @image_cache_keys[node.image_cache] = true
        extra[:image_cache] = node.image_cache
      end
      if node.prepaint_order || node.on_children_prepainted
        extra.merge!(register_paint(node), order: !node.prepaint_order.nil?, measure: !node.on_children_prepainted.nil?)
      end
      { **extra, kind: :div, display: node.display, gap: node.gap, style: node.style.pixels, group: node.group,
        group_hover: node.group_hover, tooltip: encode_tooltip(node.tooltip, &encode_child), id:, click:,
        children: node.children.map do |child|
          wire = if encode_child
                   encode_child.call(child)
                 elsif node.on_click
                   encode_visual_face(child)
                 else
                   encode(child)
                 end
          node.on_click ? card_child(wire) : wire
        end }
    end
  end

  def self.dispatch_div_click(route, id, click_count, flags, key, place, first_focus)
    @windows.fetch(route).div_click(id, ClickEvent.from(click_count, flags, key, place, first_focus))
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_div_click
end
