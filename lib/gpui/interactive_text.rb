# frozen_string_literal: true

module GPUI
  InteractiveText = Data.define(:content, :links, :size, :style)

  class LinkText
    Link = Data.define(:start, :finish, :color, :action, :tooltip, :on_hover)
    private_constant :Link

    def initialize
      @content = String.new(encoding: Encoding::UTF_8)
      @links = []
    end

    def span(content, tooltip: nil, on_hover: nil, color: nil)
      return append_text(content) if tooltip.nil? && on_hover.nil? && color.nil?

      add_range(content, color, tooltip, on_hover, nil)
    end

    private def append_text(content)
      raise TypeError, "expected String" unless content.is_a?(String)

      text = content.encode(Encoding::UTF_8)
      unless text.valid_encoding? && !text.empty? && @content.bytesize + text.bytesize <= 262_144
        raise ArgumentError, "expected nonempty UTF-8 spans totaling at most 256 KiB"
      end
      @content << text
      nil
    end

    def link(content, color: "#265fa8", tooltip: nil, on_hover: nil, &action)
      raise ArgumentError, "link requires an action" unless action

      add_range(content, color, tooltip, on_hover, action)
    end

    private def add_range(content, color, tooltip, on_hover, action)
      raise TypeError, "expected hover callback" unless on_hover.nil? || on_hover.is_a?(Proc)
      if tooltip.is_a?(String)
        tooltip = tooltip.dup.force_encoding(Encoding::UTF_8).freeze
        raise ArgumentError, "invalid tooltip" unless tooltip.valid_encoding? && !tooltip.strip.empty? && !tooltip.include?("\0")
      elsif !tooltip.nil? && !tooltip.is_a?(Tooltip)
        raise TypeError, "expected String or Tooltip"
      end
      raise ArgumentError, "too many ranges" if @links.size >= 4096
      raise TypeError, "expected String color" unless color.is_a?(String) || (!action && color.nil?)

      rgb = Style.new(color:).rgb_pixels.fetch(:color) if color
      start = @content.bytesize
      append_text(content)
      @links << Link.new(start, @content.bytesize, rgb, action, tooltip, on_hover)
      nil
    end

    def finish(size, style)
      raise ArgumentError, "interactive_text requires a link or annotated span" if @links.empty?

      # Combining marks in a following span can extend the preceding link's last grapheme.
      pending = {}
      @links.each { |link| pending[link.start] = pending[link.finish] = true }
      offset = 0
      pending.delete(0)
      @content.each_grapheme_cluster do |cluster|
        offset += cluster.bytesize
        pending.delete(offset)
      end
      raise ArgumentError, "link splits a grapheme" unless pending.empty?

      InteractiveText.new(@content.freeze, @links.freeze, size, style)
    end
  end

  class Builder
    def interactive_text(size: 14, style: nil)
      raise ArgumentError, "interactive_text requires a block" unless block_given?
      raise TypeError, "expected Integer size" unless size.is_a?(Integer)
      raise ArgumentError, "size must be 1..1024" unless size.between?(1, 1024)

      line = LinkText.new
      yield line
      append(line.finish(size, Style.new.merge(style)))
    end
  end

  class Session
    private def encode_interactive_text(node, &encode_child)
      slot = @lazy_visuals ? lazy_visual_id(:interactive_text) : (@link_slot += 1)
      active = if @lazy_visuals
                 @lazy_visuals.view.visual(@lazy_visuals.row, :link_hover, slot, 0) { |old| old || {} }
               else
                 @hovered_links ||= {}
               end
      identities = node.links.map { |link| [node.content, link.start, link.finish] }
      active.delete(slot) unless identities.include?(active[slot])
      links = node.links.each_with_index.map do |link, index|
        wire = { start: link.start, end: link.finish, color: link.color }.compact
        wire[:id] = register_action(link.action) if link.action
        wire[:tooltip] = encode_tooltip(link.tooltip, &encode_child) if link.tooltip
        if link.on_hover
          wire[:enter] = register_action(lambda do
            next if active[slot] == identities[index]

            previous = active[slot]
            active[slot] = identities[index]
            node.links.fetch(identities.index(previous)).on_hover&.call(false) if previous
            link.on_hover.call(true)
          end)
          wire[:leave] = register_action(lambda do
            previous = active.delete(slot)
            node.links.fetch(identities.index(previous)).on_hover&.call(false) if previous
          end)
        end
        wire
      end
      { kind: :interactive_text, slot: slot, content: node.content, links:, size: node.size, style: node.style.pixels }
    end
  end
end
