# frozen_string_literal: true

module GPUI
  Split = Data.define(:position, :axis, :width, :height, :min_pane, :children) do
    def bounded(value)
      extent = axis == :horizontal ? width : height
      value.clamp(min_pane, extent - Split::DIVIDER - min_pane)
    end
  end
  Split::DIVIDER = 6

  # Own this once per window; pass size and on_resize to GPUI.run.
  class Viewport
    attr_reader :on_resize

    def initialize(width, height)
      unless [width, height].all? { |n| n.is_a?(Integer) && n.between?(1, 65_535) }
        raise ArgumentError, "expected viewport dimensions in 1..65535"
      end

      @size = GPUI.state([width, height])
      @on_resize = lambda do |w, h|
        raise TypeError, "expected integer viewport dimensions" unless w.is_a?(Integer) && h.is_a?(Integer)

        # Some platforms report a zero extent when minimizing.
        size = [w.clamp(1, 65_535), h.clamp(1, 65_535)]
        @size.value = size unless @size.value == size
      end
    end

    def size = @size.value
  end

  class Builder
    def viewport(view, min_width: 1, min_height: 1, gap: 0, style: nil)
      raise TypeError, "expected Viewport" unless view.is_a?(Viewport)
      raise ArgumentError, "viewport requires a block" unless block_given?
      unless [min_width, min_height].all? { |n| n.is_a?(Integer) && n.between?(1, 65_535) }
        raise ArgumentError, "expected minimum dimensions in 1..65535"
      end

      width, height = view.size
      w = [width, min_width].max
      h = [height, min_height].max
      area = Style.new.merge(style).with(width: w, min_width: w, min_height: h)
      scroll(width:, height:, axis: :both) do |pane|
        pane.column(gap:, style: area) { |body| yield body, w, h }
      end
    end

    def center(gap: 0, style: nil, &block)
      append(Builder.layout(:center, gap, @button_style, Style.new.merge(style), &block))
    end

    def grid(columns: 1, rows: nil, gap: 0, style: nil, &block)
      validate_grid_tracks(columns, rows)
      raise ArgumentError, "gap must be 0..65535" if gap.is_a?(Integer) && gap > 65_535

      append(Builder.layout(:grid, gap, @button_style, Style.new.merge(style), columns:, rows:, &block))
    end

    private def validate_grid_tracks(columns, rows)
      unless columns.is_a?(Integer) && columns.between?(1, GRID_TRACK_LIMIT)
        raise ArgumentError, "invalid column count"
      end
      unless rows.nil? || (rows.is_a?(Integer) && rows.between?(1, GRID_TRACK_LIMIT))
        raise ArgumentError, "invalid row count"
      end
    end

    def split(position, axis: :horizontal, width: 640, height: 360, min_pane: 60, &block)
      raise TypeError, "expected integer state" unless position.is_a?(State) && position.value.is_a?(Integer)
      raise ArgumentError, "invalid split axis" unless [:horizontal, :vertical].include?(axis)
      unless [width, height, min_pane].all? { |n| n.is_a?(Integer) && n.between?(1, 65_535) }
        raise ArgumentError, "invalid pane dimensions"
      end

      extent = axis == :horizontal ? width : height
      raise ArgumentError, "panes do not fit" if extent < 2 * min_pane + Split::DIVIDER

      children = Builder.layout(:column, 0, @button_style, Style.new, &block).children
      raise ArgumentError, "split requires two children" unless children.size == 2

      append(Split.new(position, axis, width, height, min_pane, children))
    end

    def scroll(height:, width: nil, axis: :vertical, gap: 0, style: nil, handle: nil,
               restrict_scroll_to_axis: false, on_scroll: nil, &block)
      raise ArgumentError, "invalid height" unless height.is_a?(Integer) && height.positive?
      raise ArgumentError, "invalid width" unless width.nil? || (width.is_a?(Integer) && width.positive?)
      raise TypeError, "expected ScrollHandle" unless handle.nil? || handle.is_a?(ScrollHandle)
      raise TypeError, "expected boolean restrict_scroll_to_axis" unless [true, false].include?(restrict_scroll_to_axis)
      raise TypeError, "expected scroll callback" unless on_scroll.nil? || on_scroll.is_a?(Proc)
      raise ArgumentError, "on_scroll requires a handle" if on_scroll && !handle

      kind = { vertical: :scroll, horizontal: :scroll_x, both: :scroll_both }.fetch(axis) do
        raise ArgumentError, "invalid scroll axis"
      end
      viewport = Style.new.merge(style).with(height:)
      viewport = viewport.with(width:) if width
      layout = Builder.layout(kind, gap, @button_style, viewport, &block)
      return append(layout) unless handle || restrict_scroll_to_axis
      raise ArgumentError, "too many tracked children" if handle && layout.children.size > 65_535

      append(ScrollArea.new(layout, handle, restrict_scroll_to_axis, on_scroll))
    end
  end

  class Session
    def resize_split(id, position)
      split = @splits[id]
      return JSON.generate(patch: []) unless split
      raise TypeError, "expected integer offset" unless position.is_a?(Integer)

      bounded = split.bounded(position)
      return JSON.generate(patch: []) if split.position.value == bounded

      in_window { split.position.value = bounded }
      update(nil)
    end

    private

    def encode_split(node)
      # An axis change replaces the divider, even if the same State is reused.
      base = node.position.object_id << 1
      raise ArgumentError, "duplicate split state" if @splits.key?(base) || @splits.key?(base + 1)

      id = node.axis == :horizontal ? base : base + 1

      @splits[id] = node
      { kind: :split, id:, axis: node.axis, position: node.bounded(node.position.value),
        width: node.width, height: node.height, min_pane: node.min_pane, divider: Split::DIVIDER,
        children: node.children.map { |child| encode(child) } }
    end
  end

  def self.dispatch_resize(window, id, position)
    @windows.fetch(window).resize_split(id, position)
  rescue Exception => error # Preserve Ruby subscriber errors across the native loop.
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_resize
end
