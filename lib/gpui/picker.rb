# frozen_string_literal: true

module GPUI
  class Picker
    attr_reader :query, :selected

    def initialize(items, selected:)
      raise TypeError, "expected string choices" unless items.is_a?(Array) && items.all?(String)
      unless selected.is_a?(State) && selected.value.is_a?(String)
        raise TypeError, "expected a string selection state"
      end
      choices = items.map do |item|
        raise ArgumentError, "invalid choice" unless item.valid_encoding? && !item.strip.empty?

        item.dup.freeze
      end.freeze
      positions = choices.each_with_index.to_h.freeze
      raise ArgumentError, "duplicate choices" unless positions.size == choices.size
      raise ArgumentError, "unknown selection" unless positions.key?(selected.value)
      @query = GPUI.state("")
      @selected = selected
      @matches = GPUI.computed do
        term = @query.value.downcase(:fold)
        term.empty? ? choices : choices.select { |item| item.downcase(:fold).include?(term) }.freeze
      end
      @cursor = GPUI.computed do
        current = @selected.value
        original = positions.fetch(current) { raise ArgumentError, "unknown selection" }
        matches = @matches.value
        unless matches.empty?
          index = matches.equal?(choices) ? original : matches.index(current)
          GPUI.state(index || 0)
        end
      end
    end

    def render(ui, label, height, &callback)
      matches = @matches.value
      cursor = @cursor.value
      query_version = @query.version
      choice_version = @selected.version
      model = TableModel.new([label], count: matches.size) { |index| [matches.fetch(index)] }
      ui.column(gap: 6) do |col|
        col.text("#{label}: #{@selected.value}")
        col.input(@query, placeholder: "Search #{label}")
        if cursor
          col.virtual_table(model, height:, selected: cursor, focus_key: BoundFocus.new(:picker, self)) do |index|
            next unless query_version == @query.version && choice_version == @selected.version

            chosen = matches.fetch(index)
            @selected.value = chosen
            callback&.call(chosen)
          end
        else
          col.virtual_table(model, height:)
        end
      end
    end
  end

  class Builder
    def picker(label, picker, height: 180, &callback)
      validate_form_label(label)
      raise TypeError, "expected GPUI::Picker" unless picker.is_a?(Picker)

      picker.render(self, label, height, &callback)
    end
  end
end
