# frozen_string_literal: true

module GPUI
  ComputedStyle = Data.define(
    :background, :opacity, :visible, :hovered, :active,
    :color, :font, :font_size, :text_align, :decoration, :line_clamp, :truncate,
    :border, :border_width, :radius, :padding_x, :padding_y, :overflow,
    :width, :height, :min_width, :min_height, :max_width, :max_height,
    :left, :top, :grow, :phase, :source_location
  ) do
    def self.from(details, phase: nil, source_location: nil)
      values = {}
      %w[background opacity visible hovered active].each { |key| values[key.to_sym] = details.fetch(key) }
      %w[color font font_size text_align decoration line_clamp truncate border border_width radius
         padding_x padding_y overflow width height min_width min_height max_width max_height left top grow].each do |key|
        values[key.to_sym] = details[key]
      end
      values.each do |key, value|
        next if value.nil?

        case key
        when :background, :color, :border
          raise ArgumentError, "expected #RRGGBB" unless String === value && /\A#[\da-fA-F]{6}\z/.match?(value)
          values[key] = value.dup.freeze
        when :font
          raise ArgumentError, "invalid font" unless String === value
          values[key] = value.dup.freeze
        when :overflow, :text_align, :decoration
          allowed = case key
                    when :text_align then %w[left center right]
                    when :overflow then %w[hidden visible]
                    when :decoration then %w[underline strikethrough]
                    end
          raise ArgumentError, "invalid #{key}" unless allowed.include?(value)

          values[key] = value.to_sym
        when :visible, :hovered, :active, :truncate
          raise ArgumentError, "expected boolean" unless value == true || value == false
        when :line_clamp
          raise ArgumentError, "invalid line clamp" unless Integer === value && value.positive?
        else
          raise ArgumentError, "expected finite #{key}" unless (Integer === value || Float === value) && value.finite?
          values[key] = value.to_f
        end
      end
      new(**values, phase:, source_location:)
    end
  end

  ElementFrame = Data.define(:bounds, :style) do
    def source_location
      style.source_location
    end
  end
  CustomElement = Data.define(:key, :interactivity, :style)

  # A reusable, stateless definition. The host keeps one prepaint result per
  # mounted instance, never a pointer to GPUI's frame or layout storage.
  class Interactivity
    def initialize(request_layout: nil, prepaint: nil, &paint)
      raise ArgumentError, "expected a paint block" unless paint
      [request_layout, prepaint].each do |callback|
        raise TypeError, "expected a Proc" unless callback.nil? || Proc === callback
      end
      @locations = { layout: request_layout, prepaint:, paint: }.transform_values do |callback|
        path, line = callback&.source_location
        [path.dup.freeze, line].freeze if path
      end.freeze
      @layout = request_layout
      @prepaint = prepaint
      @paint = paint
      freeze
    end

    def source_location(phase = :paint)
      @locations.fetch(phase) { raise ArgumentError, "expected :layout, :prepaint or :paint" }
    end

    def request_layout(style)
      size = @layout&.call(style)
      return if size.nil?

      unless Array === size && size.length == 2 && size.all? do |d|
        (Integer === d || Float === d) && d.finite? && d.positive? && d <= 65_535
      end
        raise ArgumentError, "expected [width, height] with dimensions in (0, 65535]"
      end
      size.map(&:to_f).freeze
    end

    def prepaint(frame)
      @prepaint&.call(frame)
    end

    def paint(drawing, frame, prepared)
      @paint.call(drawing, frame, prepared)
    end
  end

  class Builder
    def custom_element(key:, interactivity:, style: nil)
      raise TypeError, "expected GPUI::Interactivity" unless Interactivity === interactivity

      key = normalize_focus_key(key)
      raise ArgumentError, "custom element requires a stable key" unless key

      append(CustomElement.new(key, interactivity, Style.new.merge(style)))
    end
  end

  class Session
    def custom_layout(id, generation, details)
      paint_hook(id, generation, CustomElement) do |node|
        node.interactivity.request_layout(phase_style(node, :layout, details))
      end
    end

    def custom_prepaint(id, generation, bounds, details)
      paint_hook(id, generation, CustomElement) do |node, values|
        values.delete(id)
        frame = ElementFrame.new(PaintBounds.from(bounds), phase_style(node, :prepaint, details))
        values[id] = node.interactivity.prepaint(frame)
        true
      end
    end

    def custom_paint(id, generation, bounds, details)
      paint_hook(id, generation, CustomElement) do |node, values|
        prepared = values.delete(id) { raise KeyError, "custom element not prepainted" }
        box = PaintBounds.from(bounds)
        next if box.width.zero? || box.height.zero?

        pen = Drawing.new(box.width, box.height)
        node.interactivity.paint(pen, ElementFrame.new(box, phase_style(node, :paint, details)), prepared)
        JSON.generate(pen.finish.to_h)
      end
    end

    private def phase_style(node, phase, details)
      ComputedStyle.from(details, phase:, source_location: node.interactivity.source_location(phase))
    end

    private def encode_custom_element(node)
      raise ArgumentError, "duplicate custom element key" if @custom_keys.key?(node.key)

      @custom_keys[node.key] = true
      id = @focus_slots.register(:custom_element, node.key)
      register_paint(node).merge(kind: :custom_element, id:, style: node.style.pixels)
    end
  end
end
