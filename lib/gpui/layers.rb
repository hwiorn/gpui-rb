# frozen_string_literal: true

module GPUI
  Anchored = Data.define(:anchor, :position, :offset, :position_mode, :fit, :margin,
                         :attach, :corner, :on_mouse_down_out, :child)
  Deferred = Data.define(:priority, :child)

  class Builder
    ANCHORS = %i[top_left top_center top_right left_center right_center bottom_left bottom_center bottom_right].freeze
    private_constant :ANCHORS

    def anchored(x: nil, y: nil, anchor: :top_left, offset: [0, 0], position_mode: :window,
                 fit: :switch, margin: 0, attach: nil, corner: :bottom_left, on_mouse_down_out: nil, &block)
      raise ArgumentError, "invalid layer anchor" unless ANCHORS.include?(anchor) && ANCHORS.include?(corner)
      raise ArgumentError, "expected :local or :window" unless %i[local window].include?(position_mode)
      raise ArgumentError, "expected :snap or :switch" unless %i[snap switch].include?(fit)
      raise ArgumentError, "set both x and y or neither" unless x.nil? == y.nil?
      raise ArgumentError, "choose a position or attachment" unless x.nil? || attach.nil?
      unless on_mouse_down_out.nil? || on_mouse_down_out.is_a?(Proc)
        raise TypeError, "expected an outside-click callback"
      end

      margin = margin.is_a?(Array) ? layer_coordinates(margin, 4) : layer_coordinate(margin)
      edges = Array(margin)
      raise ArgumentError, "margin must be nonnegative" if edges.any?(&:negative?)
      raise ArgumentError, "margin requires fit: :snap" if fit != :snap && edges.any?(&:positive?)

      position = layer_coordinates([x, y], 2) unless x.nil?
      offset = layer_coordinates(offset, 2)
      unless attach.nil?
        attach = layer_coordinates(attach, 4)
        raise ArgumentError, "expected positive target dimensions" unless attach[2].positive? && attach[3].positive?
      end

      append(Anchored.new(anchor, position, offset, position_mode, fit, margin, attach, corner,
                          on_mouse_down_out, layer_child(&block)))
    end

    def deferred(priority: 0, &block)
      raise TypeError, "expected Integer priority" unless priority.is_a?(Integer)
      raise ArgumentError, "priority must be 0..65535" unless priority.between?(0, 65_535)

      append(Deferred.new(priority, layer_child(&block)))
    end

    private

    def layer_child
      raise ArgumentError, "layer requires a block" unless block_given?

      builder = Builder.new(@button_style)
      yield builder
      raise ArgumentError, "layer requires exactly one child" unless builder.children.one?

      builder.children.first
    end

    def layer_coordinates(values, count)
      raise TypeError, "expected an array of coordinates" unless values.is_a?(Array)
      raise ArgumentError, "expected #{count} coordinates" unless values.length == count

      values.map { |v| layer_coordinate(v) }.freeze
    end

    def layer_coordinate(value)
      raise TypeError, "expected Integer or Float" unless value.is_a?(Integer) || value.is_a?(Float)
      raise ArgumentError, "invalid layer coordinate" unless value.abs <= 16_777_216

      value
    end
  end

  class Session
    def layer_out(id)
      callback = @pointers[id]&.fetch(:mouse_down_out, nil)
      return unless callback

      in_window { callback.call }
      interaction_update
    end

    private def encode_layer(node)
      if node.is_a?(Deferred)
        return { kind: :deferred, priority: node.priority, child: encode(node.child) }
      end

      outside = @pointers.register({ mouse_down_out: node.on_mouse_down_out }.freeze) if node.on_mouse_down_out
      { kind: :anchored, position: node.position, anchor: node.anchor, offset: node.offset,
        position_mode: node.position_mode, fit: node.fit, margin: node.margin, attach: node.attach,
        corner: node.corner, outside:, child: encode(node.child) }
    end
  end

  def self.dispatch_layer_out(route, id)
    @windows.fetch(route).layer_out(id)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_layer_out
end
