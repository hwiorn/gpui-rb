# frozen_string_literal: true

module GPUI
  class Calendar
    Day = Data.define(:date, :selected, :enabled)

    def initialize(value, min: nil, max: nil)
      require "date"

      @min = min.nil? ? "0001-01-01" : canonical(min)
      @max = max.nil? ? "9999-12-31" : canonical(max)
      raise ArgumentError, "min exceeds max" if @min > @max

      @selected = State.new(checked(value))
      @visible = State.new(value[0, 7])
    end

    def value = @selected.value
    def month = @visible.value

    def select(iso)
      day = checked(iso)
      changed = value != day
      GPUI.batch do
        @selected.value = day if changed
        @visible.value = day[0, 7] unless month == day[0, 7]
      end
      changed
    end

    def move(months)
      raise TypeError, "expected integer month offset" unless months.is_a?(Integer)
      return false if months.zero? || !months.between?(-119_987, 119_987)

      target = first_day >> months
      return false unless in_range?(target)

      @visible.value = target.strftime("%Y-%m")
      true
    end

    def render(ui, day_style: nil, &change)
      raise TypeError, "expected a day style callback" unless day_style.nil? || day_style.is_a?(Proc)

      first = first_day
      version = @visible.version
      ui.column(gap: 6) do |picker|
        picker.row(gap: 6, style: GPUI.style(align: :center)) do |bar|
          bar.button("Previous month", disabled: !in_range?(first << 1)) { move(-1) if version == @visible.version }
          bar.text(first.strftime("%B %Y"), weight: :bold, style: GPUI.style(width: 144, text_align: :center))
          bar.button("Next month", disabled: !in_range?(first >> 1)) { move(1) if version == @visible.version }
        end
        picker.grid(columns: 7, gap: 3) do |grid|
          centered = GPUI.style(text_align: :center)
          %w[Mon Tue Wed Thu Fri Sat Sun].each { |name| grid.text(name, style: centered) }
          (first.cwday - 1).times { grid.text("") }
          first.upto((first >> 1) - 1) do |date|
            iso = date.iso8601.freeze
            enabled = iso.between?(@min, @max)
            day = Day.new(iso, iso == value, enabled)
            style = default_style(day).merge(day_style&.call(day))
            grid.button(date.day.to_s, tooltip: iso, disabled: !enabled, style:) do
              change&.call(iso) if version == @visible.version && select(iso)
            end
          end
        end
      end
    end

    private

    def canonical(text)
      raise TypeError, "expected a date string" unless text.is_a?(String)
      unless text.ascii_only? && /\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/.match?(text) &&
             !text.start_with?("0000") && ::Date.valid_date?(*text.split("-").map(&:to_i), ::Date::GREGORIAN)
        raise ArgumentError, "expected a Gregorian date YYYY-MM-DD"
      end

      text.dup.freeze
    end

    def checked(text)
      date = canonical(text)
      raise ArgumentError, "date outside calendar bounds" unless date.between?(@min, @max)

      date
    end

    def first_day
      ::Date.new(month[0, 4].to_i, month[5, 2].to_i, 1, ::Date::GREGORIAN)
    end

    def in_range?(date)
      date.year.between?(1, 9999) && date.strftime("%Y-%m").between?(@min[0, 7], @max[0, 7])
    end

    def default_style(day)
      base = GPUI.style(text_align: :center, padding: 6)
      return base.with(opacity: 0.5) unless day.enabled
      return base unless day.selected

      base.with(background: "#265fa8", hover: "#265fa8", color: "#ffffff")
    end
  end

  class Builder
    def date_picker(calendar, day_style: nil, &change)
      raise TypeError, "expected GPUI::Calendar" unless calendar.is_a?(Calendar)

      calendar.render(self, day_style:, &change)
    end
  end
end
