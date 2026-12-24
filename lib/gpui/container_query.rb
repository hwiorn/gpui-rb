# frozen_string_literal: true

module GPUI
  ContainerQuery = Data.define(:width, :height, :button_style, :render, :focus_key, :fractional) do
    def self.validate_measurement(width, height, fractional = false)
      if fractional
        unless [width, height].all? { |n| n.is_a?(Float) && n.finite? && n >= 0 }
          raise ArgumentError, "expected finite nonnegative fractional dimensions"
        end
        return
      end
      unless [width, height].all? { |n| n.is_a?(Integer) && n.between?(0, 65_535) }
        raise ArgumentError, "expected container dimensions in 0..65535"
      end
    end
  end

  class Builder
    def container_query(width: nil, height: nil, focus_key: nil, fractional: false, &render)
      raise TypeError, "expected boolean fractional" unless [true, false].include?(fractional)
      raise ArgumentError, "expected a container query block" unless render
      unless [width, height].all? { |n| n.nil? || (n.is_a?(Integer) && n.between?(1, 65_535)) }
        raise ArgumentError, "expected container width and height in 1..65535"
      end

      append(ContainerQuery.new(width, height, @button_style, render, normalize_focus_key(focus_key), fractional))
    end
  end

  class Session
    def container_content(id, generation, width, height)
      return unless generation == @table_generation && !retired_viewport?(id)
      raise "recursive container query" if @rendering_query
      raise IndexError, "invalid container query" unless id.is_a?(Integer) && id >= 0

      view = @lists.fetch(id)
      raise IndexError, "invalid container query" unless view.node.is_a?(ContainerQuery)

      if view.node.fractional
        width = width.to_f if width.is_a?(Integer)
        height = height.to_f if height.is_a?(Integer)
      end
      ContainerQuery.validate_measurement(width, height, view.node.fractional)
      content = render_container(view, width, height)
      content if @lists[id].equal?(view)
    end

    private

    def render_container(view, width, height)
      @rendering_query = true
      view.reset
      child = track_reads(view.dependencies) do
        box = Builder.new(view.node.button_style)
        view.node.render.call(box, width, height)
        raise ArgumentError, "container query requires content" if box.children.empty?

        # GPUI measures one root. Preserve a single child's own layout.
        root = box.children.one? ? box.children.first : Layout.new(:column, 0, box.children.freeze, Style.new, nil)

        # Layout changes can retire focus, but a resize must not restart GIFs.
        encode_list_item(root, view, [width, height], visual_row: :container, viewports: true)
      end
      payload = JSON.generate(child)
      @image_stores.publish(view)
      @scrolls.publish(view)
      subscribe if @active
      payload
    rescue StandardError
      view.reset
      @image_stores.publish(view)
      @scrolls.publish(view)
      raise
    ensure
      @rendering_query = false
    end

    def encode_container_query(node, controls = @controls)
      controls.add(:container_query, node) do |key|
        id = register_viewport(node, key)
        frame = { kind: :container_query, id:, generation: @table_generation, width: node.width, height: node.height }
        frame[:fractional] = true if node.fractional
        frame
      end
    end
  end

  def self.dispatch_container_query(route, id, generation, width, height)
    @windows.fetch(route).container_content(id, generation, width, height)
  rescue Exception => error # Preserve the original Ruby error across the native loop.
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_container_query
end
