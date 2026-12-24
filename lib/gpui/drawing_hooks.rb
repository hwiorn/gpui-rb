# frozen_string_literal: true

module GPUI
  PaintBounds = Data.define(:x, :y, :width, :height) do
    def self.from(values)
      unless values.is_a?(Array) && values.size == 4 && values.all? { |v| (Integer === v || Float === v) && v.finite? } &&
             values[2] >= 0 && values[3] >= 0
        raise ArgumentError, "invalid paint bounds"
      end

      new(*values.map(&:to_f))
    end
  end

  MeasuredCanvas = Data.define(:style, :prepaint, :paint)

  class Builder
    def measured_canvas(style: nil, prepaint: nil, &paint)
      raise ArgumentError, "expected a paint block" unless paint
      raise TypeError, "expected a prepaint proc" unless prepaint.nil? || Proc === prepaint

      append(MeasuredCanvas.new(Style.new.merge(style), prepaint, paint))
    end
  end

  class Session
    def layer_order(id, generation)
      paint_hook(id, generation, Div) do |node|
        count = node.children.length
        indices = node.prepaint_order.call(count)
        unless indices.is_a?(Array) && indices.length == count &&
               indices.all? { |i| i.is_a?(Integer) && i.between?(0, count - 1) } && indices.uniq.size == count
          raise ArgumentError, "prepaint order must be a permutation of child indices"
        end
        indices.dup
      end
    end

    def layer_bounds(id, generation, bounds)
      paint_hook(id, generation, Div, observer: true) do |node|
        raise ArgumentError, "invalid child count" unless bounds.length == node.children.length

        node.on_children_prepainted.call(bounds.map { |box| PaintBounds.from(box) }.freeze)
        @dirty == true
      end
    end

    def canvas_prepaint(id, generation, bounds)
      paint_hook(id, generation, MeasuredCanvas) do |node, values|
        values.delete(id)
        box = PaintBounds.from(bounds)
        values[id] = node.prepaint&.call(box)
        true
      end
    end

    def canvas_paint(id, generation, bounds)
      paint_hook(id, generation, MeasuredCanvas) do |node, values|
        value = values.delete(id) { raise KeyError, "canvas not prepainted" }
        box = PaintBounds.from(bounds)
        next if box.width.zero? || box.height.zero?

        pen = Drawing.new(box.width, box.height)
        node.paint.call(pen, box, value)
        JSON.generate(pen.finish.to_h)
      end
    end

    private

    def paint_hook(id, generation, type, observer: false)
      return if generation != @table_generation || @desktop.closed?
      raise IndexError, "invalid measurement id" unless Integer === id && id >= 0

      if id >= FIRST_LIST_BUTTON
        view = @lists.find { |list| list.paint_hooks.key?(id) }
        return unless view

        node = view.paint_hooks.fetch(id)
      else
        node = @paint_hooks.fetch(id)
      end
      raise TypeError, "invalid measurement type" unless type === node

      # Bounds are an observation, not a render computation. A subscriber may
      # publish them now; the native wake schedules a separate update after paint.
      return in_window { yield node } if observer

      value = in_window { track_reads(view ? view.dependencies : @dependencies) { yield node, view ? view.prepaint_values : @prepaint_values } }
      subscribe if @active
      value
    end

    def register_paint(node)
      if @lazy_visuals
        hook = next_list_token
        @lazy_visuals.view.paint_hooks[hook] = node
      else
        hook = @paint_hooks.size
        @paint_hooks << node
      end
      { hook:, generation: @table_generation }
    end
  end

  def self.dispatch_paint_hook(route, id, generation, event, json)
    session = @windows.fetch(route)
    case event
    when "layout" then session.custom_layout(id, generation, JSON.parse(json, freeze: true))
    when "custom_prepaint" then session.custom_prepaint(id, generation, *JSON.parse(json, freeze: true))
    when "custom_paint" then session.custom_paint(id, generation, *JSON.parse(json, freeze: true))
    when "order" then session.layer_order(id, generation)
    when "bounds" then session.layer_bounds(id, generation, JSON.parse(json))
    when "prepare" then session.canvas_prepaint(id, generation, JSON.parse(json))
    when "paint" then session.canvas_paint(id, generation, JSON.parse(json))
    else raise ArgumentError, "invalid paint phase"
    end
  rescue Exception => error # Preserve the original exception across the GPUI loop.
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_paint_hook
end
