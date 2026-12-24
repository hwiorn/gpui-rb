# frozen_string_literal: true

module GPUI
  class Path
    class Builder
      def initialize
        @commands = []
      end

      def move_to(x, y)
        raise ArgumentError, "empty subpath" if @commands.last&.fetch(:op) == :move_to

        append(:move_to, x:, y:)
      end

      def line_to(x, y)
        append(:line_to, x:, y:)
      end

      def curve_to(x, y, cx, cy)
        append(:curve_to, x:, y:, cx:, cy:)
      end

      def cubic_bezier_to(x, y, cx1, cy1, cx2, cy2)
        append(:cubic_bezier_to, x:, y:, cx1:, cy1:, cx2:, cy2:)
      end

      def arc_to(x, y, rx:, ry:, rotation: 0, large_arc: false, sweep: true)
        unless [large_arc, sweep].all? { |v| v.equal?(true) || v.equal?(false) }
          raise TypeError, "expected boolean arc flags"
        end
        [rx, ry].each do |radius|
          raise ArgumentError, "invalid radius" unless number(radius) >= 0.01
        end
        raise ArgumentError, "invalid rotation" unless number(rotation).abs <= 360

        append(:arc_to, x:, y:, rx:, ry:, rotation:, large_arc:, sweep:)
      end

      def close
        raise ArgumentError, "close requires a segment" if @commands.last&.fetch(:op) == :move_to

        append(:close)
      end

      def finish
        if @commands.empty? || @commands.last.fetch(:op) == :move_to
          raise ArgumentError, "path requires a segment"
        end

        @commands.freeze
      end

      private

      def append(op, **values)
        raise ArgumentError, "path exceeds 4096 commands" if @commands.size >= 4096
        if op != :move_to && (@commands.empty? || @commands.last.fetch(:op) == :close)
          raise ArgumentError, "begin a subpath with move_to"
        end
        values.each { |k, v| number(v) unless k == :sweep || k == :large_arc }
        @commands << values.merge(op:).freeze
        nil
      end

      def number(value)
        raise TypeError, "expected numeric coordinate" unless Integer === value || Float === value
        raise ArgumentError, "invalid path coordinate" unless value.abs <= 16_777_216

        value
      end
    end

    attr_reader :commands

    def initialize
      raise ArgumentError, "expected a path block" unless block_given?

      builder = Builder.new
      yield builder
      @commands = builder.finish
      freeze
    end
  end

  class Drawing
    def path(shape = nil, fill: nil, stroke: nil, width: nil, dash: nil, opacity: 1,
             cap: nil, join: nil, miter_limit: nil, fill_rule: nil, &build)
      raise ArgumentError, "expected fill or stroke" if fill.nil? && stroke.nil?
      if stroke.nil? && (!width.nil? || !dash.nil?)
        raise ArgumentError, "width and dash require stroke"
      end
      line = stroke_shape(cap, join, miter_limit)
      raise ArgumentError, "cap, join and miter_limit require stroke" if stroke.nil? && !line.empty?
      raise ArgumentError, "fill_rule requires fill" if fill.nil? && !fill_rule.nil?

      data = { kind: :path, commands: path_data(shape, &build), opacity: bounded(opacity, 0..1), **line, **fill_shape(fill_rule) }
      data[:fill] = color_code(fill) unless fill.nil?
      unless stroke.nil?
        data[:stroke] = color_code(stroke)
        data[:width] = dimension(width.nil? ? 1 : width)
        data[:dash] = dash_pattern(dash) unless dash.nil?
      end
      @shapes << data.freeze
      nil
    end

    def gradient_path(shape = nil, from:, to:, angle: 0, start: 0, stop: 1, space: :srgb,
                      opacity: 1, from_opacity: 1, to_opacity: 1, fill_rule: nil, &build)
      gradient = ramp(to, angle, start, stop, space, from_opacity, to_opacity)
      gradient[:color] = color_code(from)
      gradient[:opacity] = opacity unless bounded(opacity, 0..1) == 1
      @shapes << { kind: :path, commands: path_data(shape, &build), gradient: gradient.freeze, **fill_shape(fill_rule) }.freeze
      nil
    end

    private

    def path_data(shape, &build)
      raise ArgumentError, "provide a path or block, not both" if build && !shape.nil?

      shape = Path.new(&build) if build
      raise TypeError, "expected GPUI::Path" unless shape.instance_of?(Path)

      shape.commands
    end

    def dash_pattern(values)
      raise TypeError, "expected an array of dash lengths" unless Array === values
      raise ArgumentError, "expected 1..64 dash lengths" unless values.size.between?(1, 64)

      values.map { |v| bounded(v, 0.25..65_535) }.freeze
    end
  end
end
