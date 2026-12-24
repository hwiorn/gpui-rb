# frozen_string_literal: true

module GPUI
  # A builder scoped to one native layout request. Button tokens belong to the visible frame.
  class MotionFrame
    attr_reader :segment, :progress, :position

    def initialize(builder, segment, progress, buttons:, button_style:)
      @builder = builder
      @buttons = buttons
      @button_style = button_style
      @segment = segment
      @progress = progress
      @position = segment + progress
      @depth = @count = 0
      yield self
    ensure
      @builder = nil
    end

    def text(content, size: 14, weight: :normal, style: nil)
      reserve
      raise RangeError, "motion label exceeds 4096 bytes" if String === content && content.bytesize > 4096

      @builder.text(content, size:, weight:, style:)
      nil
    end

    def canvas(width:, height:, &block)
      reserve
      @builder.canvas(width:, height:, &block)
      nil
    end

    def button(label, style: nil, disabled: false, focus_key: nil, &action)
      reserve
      raise ArgumentError, "visual content cannot contain controls" unless @buttons
      raise RangeError, "motion label exceeds 4096 bytes" if String === label && label.bytesize > 4096

      @builder.button(label, style:, disabled:, focus_key:, &action)
      nil
    end

    # Insert the builder's children inline. The block's return value is never sent to GPUI.
    def content(&block)
      raise "motion frame expired" unless @builder
      raise ArgumentError, "expected a motion content block" unless block

      builder = Content.new(@button_style)
      children = builder.compose(&block)
      children.each { |child| builder.validate_motion_child(child, @depth, !@buttons) { reserve } }
      @builder.children.concat(children)
      nil
    end

    def row(gap: 0, style: nil, &block)
      group(:row, gap, style, &block)
    end

    def column(gap: 0, style: nil, &block)
      group(:column, gap, style, &block)
    end

    private

    class Content < Builder
      def compose
        yield self
        raise ArgumentError, "expected at least one motion child" if children.empty?

        children
      ensure
        children.freeze
      end

      # Count opaque faces and placeholders too. Even in an interactive frame,
      # a nested control's appearance must not introduce another click target.
      def validate_motion_child(node, depth, visual_only = false, &reserve)
        reserve.call
        raise RangeError, "motion frame exceeds 8 nested layouts" if depth > 8

        case node
        when Layout, Div
          raise RangeError, "motion frame exceeds 8 nested layouts" if depth >= 8

          face = node.is_a?(Div) && node.on_click
          node.children.each { |child| validate_motion_child(child, depth + 1, face, &reserve) }
        when Interactive, TabGroup, Accessible
          validate_motion_child(node.child, depth + 1, node.is_a?(Interactive), &reserve)
        when Button
          raise RangeError, "motion label exceeds 4096 bytes" if node.label.bytesize > 4096

          validate_motion_child(node.appearance, depth + 1, true, &reserve) if node.appearance
          validate_motion_child(node.tooltip.child, depth + 1, false, &reserve) if node.tooltip.is_a?(Tooltip)
        when Text, TextLayout, InteractiveText
          raise RangeError, "motion label exceeds 4096 bytes" if node.content.bytesize > 4096
        when RichText
          raise RangeError, "motion label exceeds 4096 bytes" if node.spans.sum { |s| s.content.bytesize } > 4096
        when Image, ImageBytes
          [node.loading, node.fallback].each do |status|
            validate_motion_child(status.layout, depth + 1, false, &reserve) if status.is_a?(ImageStatus)
          end
        when Motion, Spring, OpacitySequence
          raise ArgumentError, "nested motion is not supported in live content"
        end
        validate_face(node) if visual_only
      end
    end
    private_constant :Content

    def reserve
      raise "motion frame expired" unless @builder
      raise RangeError, "motion frame exceeds 64 elements" if @count >= 64

      @count += 1
    end

    def group(kind, gap, style)
      reserve
      raise ArgumentError, "expected a layout block" unless block_given?
      raise RangeError, "motion frame exceeds 8 nested layouts" if @depth >= 8

      parent = @builder
      parent.public_send(kind, gap:, style:) do |inner|
        @builder = inner
        @depth += 1
        yield self
        raise ArgumentError, "empty motion layout" if inner.children.empty?
      ensure
        @depth -= 1
        @builder = parent
      end
      nil
    end
  end

  class Session
    LiveEasing = Data.define(:curve, :segment)
    LiveMap = Data.define(:node, :view)
    LiveFrame = Data.define(:node, :view, :button_style, :buttons)
    private_constant :LiveEasing, :LiveMap, :LiveFrame

    def motion_easing(id, generation, segment, progress)
      guard_motion(id, generation, LiveEasing) do |easing|
        raise ArgumentError, "invalid easing segment" unless Integer === segment && segment == easing.segment

        Animation.evaluate(easing.curve, progress)
      end
    end

    def motion_map(id, generation, segment, progress)
      view = nil
      guard_motion(id, generation, LiveMap) do |map|
        view = map.view
        node = map.node
        check_motion_phase(node, segment, progress)
        element = MotionElement.new(node.child, segment, progress, segment + progress)
        style = node.map_element.call(element)
        raise TypeError, "expected a GPUI::Style from map_element" unless style.is_a?(Style)

        encode_motion_payload(style.pixels)
      end
    rescue Exception # A failed mapper skips render_frame, so retire its previous controls here.
      view&.reset
      @image_stores.publish(view) if view
      raise
    end

    def motion_frame(id, generation, segment, progress)
      view = nil
      payload = guard_motion(id, generation, LiveFrame) do |frame|
        view = frame.view
        view.reset
        check_motion_phase(frame.node, segment, progress)
        root = track_reads(view.dependencies) do
          Builder.layout(:column, 0, frame.button_style, Style.new) do |builder|
            MotionFrame.new(builder, segment, progress, buttons: frame.buttons, button_style: frame.button_style,
                            &frame.node.render_frame)
          end
        end
        next if root.children.empty?

        encode_motion_payload(encode_list_item(root, view, segment))
      end
      @image_stores.publish(view) if view
      payload
    rescue Exception # An incomplete render must not leave partially registered actions.
      view&.reset
      @image_stores.publish(view) if view
      raise
    end

    private

    def register_motion_easing(curve, segment = 0)
      raise ArgumentError, "expected a one-argument easing" unless Animation.live_easing?(curve)

      register_paint(LiveEasing.new(curve, segment))
    end

    def live_motion_frame(node)
      key = ControlScope::Key.new([:motion, node.key], node.key, 1, 0)
      view = @lists.fetch(register_viewport(node, key))
      button_style = Theme.resolve(@options.fetch(:theme), @options.fetch(:density)).last
      LiveFrame.new(node, view, button_style, !@in_visual_face)
    end

    def check_motion_phase(node, segment, progress)
      unless Integer === segment && segment.between?(0, node.frames.length - 2) && Float === progress && progress.finite?
        raise ArgumentError, "invalid motion frame"
      end
    end

    def encode_motion_payload(wire)
      json = JSON.generate(wire)
      raise RangeError, "motion frame exceeds 65536 bytes" if json.bytesize > 65_536

      json
    end

    def guard_motion(id, generation, type)
      raise "recursive motion callback" if @rendering_motion

      paint_hook(id, generation, type) do |hook|
        @rendering_motion = true
        value = yield hook
        value if generation == @table_generation && !@desktop.closed?
      ensure
        @rendering_motion = false
      end
    end
  end

  def self.dispatch_motion_easing(route, id, generation, segment, progress)
    @windows.fetch(route).motion_easing(id, generation, segment, progress)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_motion_easing

  def self.dispatch_motion_map(route, id, generation, segment, progress)
    @windows.fetch(route).motion_map(id, generation, segment, progress)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_motion_map

  def self.dispatch_motion_frame(route, id, generation, segment, progress)
    @windows.fetch(route).motion_frame(id, generation, segment, progress)
  rescue Exception => error # Preserve the original exception across the GPUI loop.
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_motion_frame
end
