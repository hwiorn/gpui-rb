# frozen_string_literal: true

module GPUI
  module Plot
    module_function

    def check(values, count, width, height)
      raise ArgumentError, "expected #{count} samples" unless values.is_a?(Array) && count.cover?(values.length)
      return if [width, height].all? { |n| n.is_a?(Integer) && n.between?(8, 65_535) }

      raise ArgumentError, "expected dimensions in 8..65535"
    end

    def number(value)
      unless (value.is_a?(Float) || value.is_a?(Integer)) && value.to_f.finite?
        raise ArgumentError, "expected a finite number"
      end
      value.to_f
    end

    def scale(values, height)
      low, high = values.minmax
      return ->(_) { height / 2.0 } if high == low

      # Normalize before subtraction to avoid overflow for opposite extremes.
      magnitude = [high.abs, low.abs].max
      top = high / magnitude
      span = top - low / magnitude
      ->(value) { 2 + (height - 4) * ((top - value / magnitude) / span).clamp(0.0, 1.0) }
    end

    def cursor_index(index, length)
      return if index.nil? || (index.is_a?(Integer) && index.between?(0, length - 1))

      raise ArgumentError, "cursor outside series"
    end

    def crosshair(drawing, width, height, x, y, color)
      drawing.line(x, 0, x, height, color:)
      drawing.line(0, y, width, y, color:)
    end

    def grid(drawing, width, height, color)
      return unless color

      1.upto(3) do |i|
        y = 2 + (height - 4) * i / 4.0
        drawing.line(0, y, width, y, color:)
      end
    end
  end
  private_constant :Plot

  class Builder
    def line_plot(values, width:, height:, color: "#265fa8", grid: nil, cursor: nil, cursor_color: "#A0B2C9")
      Plot.check(values, 2..4096, width, height)
      Plot.cursor_index(cursor, values.size)
      values = values.map { |v| Plot.number(v) }
      y = Plot.scale(values, height)
      step = (width - 4).fdiv(values.size - 1)
      canvas(width:, height:) do |drawing|
        Plot.grid(drawing, width, height, grid)
        Plot.crosshair(drawing, width, height, 2 + step * cursor, y.call(values[cursor]), cursor_color) if cursor
        drawing.polyline(values.each_with_index.map { |v, i| [2 + step * i, y.call(v)] }, color:, width: 2)
      end
    end

    def candlestick_plot(bars, width:, height:, up: "#16826c", down: "#c43c48", volume: nil, grid: nil, cursor: nil, cursor_color: "#A0B2C9")
      Plot.check(bars, 1..1024, width, height)
      Plot.cursor_index(cursor, bars.size)
      bars = bars.map do |bar|
        raise ArgumentError, "expected [open, high, low, close]" unless bar.is_a?(Array) && bar.size == 4
        open, high, low, close = values = bar.map { |n| Plot.number(n) }
        raise ArgumentError, "invalid OHLC range" unless open.between?(low, high) && close.between?(low, high)

        values
      end
      unless volume.nil?
        raise ArgumentError, "volume must match bars" unless volume.is_a?(Array) && volume.size == bars.size
        volume = volume.map { |v| Plot.number(v) }
        raise ArgumentError, "negative volume" if volume.any?(&:negative?)
      end
      band = volume ? height / 5.0 : 0
      peak = volume&.max
      y = Plot.scale(bars.flatten, height - band)
      step = (width - 4).fdiv(bars.length)
      body = step * 0.68
      canvas(width:, height:) do |drawing|
        Plot.grid(drawing, width, height - band, grid)
        bars.each_with_index do |(open, high, low, close), i|
          color = close >= open ? up : down
          x = 2 + (i + 0.5) * step
          top, bottom = [y.call(open), y.call(close)].minmax
          drawing.line(x, y.call(high), x, y.call(low), color:) if high > low
          drawing.rect(x - body / 2, top, body, [1, bottom - top].max, fill: color)
          next unless volume && volume[i].positive?

          h = band * (volume[i] / peak)
          drawing.rect(x - body / 2, height - h, body, h, fill: color) if h.positive?
        end
        if cursor
          Plot.crosshair(drawing, width, height, 2 + (cursor + 0.5) * step, y.call(bars[cursor][3]), cursor_color)
        end
      end
    end
  end
end

module GPUI
  # A zero-based viewport onto an append-only series, independent of the data provider.
  class ChartViewport
    Position = Data.define(:count, :width, :finish, :cursor)
    private_constant :Position

    def initialize(count:, length: 60, min_length: 15, max_length: 120)
      [count, length, min_length, max_length].each { |value| positive(value) }
      raise ArgumentError, "invalid length bounds" unless min_length <= max_length

      @min = min_length
      @max = max_length
      width = length.clamp(@min, @max)
      @position = GPUI.state(Position.new(count, width, count, [count, width].min - 1))
    end

    def count
      @position.value.count
    end

    def count=(value)
      positive(value)
      p = @position.value
      n = [value, p.width].min
      finish = live? ? value : p.finish.clamp(n, value)
      change(p.with(count: value, finish:, cursor: [p.cursor + n - length, 0].max))
    end

    def length
      [count, @position.value.width].min
    end

    def cursor
      @position.value.cursor
    end

    def range
      finish = @position.value.finish
      (finish - length)...finish
    end

    def live?
      @position.value.finish == count
    end

    def pan(delta)
      raise TypeError, "expected integer offset" unless delta.is_a?(Integer)

      p = @position.value
      change(p.with(finish: (p.finish + delta).clamp(length, count)))
    end

    def zoom(length)
      positive(length)
      p = @position.value
      width = length.clamp(@min, @max)
      n = [width, count].min
      finish = [p.finish, n].max
      cursor = (range.begin + p.cursor - (finish - n)).clamp(0, n - 1)
      change(p.with(width:, finish:, cursor:))
    end

    def seek(index)
      raise TypeError, "expected integer cursor" unless index.is_a?(Integer)
      raise IndexError, "cursor outside viewport" unless index.between?(0, length - 1)

      change(@position.value.with(cursor: index))
    end

    def live!
      change(@position.value.with(finish: count, cursor: length - 1))
    end

    private

    def positive(value)
      raise TypeError, "expected integer" unless value.is_a?(Integer)
      raise ArgumentError, "expected positive value" unless value.positive?
    end

    def change(next_position)
      @position.value = next_position unless @position.value == next_position
      self
    end
  end
end
