# frozen_string_literal: true

module GPUI
  class DataGrid
    View = Data.define(:rows, :query, :order, :ordered, :lookup, :visible, :index, :model, :preferred)
    private_constant :View

    attr_reader :headers

    def initialize(headers, rows:, key: 0, &format_cell)
      unless headers.is_a?(Array) && !headers.empty? && headers.all? { |h| h.is_a?(String) && !h.strip.empty? }
        raise ArgumentError, "expected nonempty column names"
      end

      @headers = headers.map { |h| h.dup.freeze }.freeze
      @key = check_column(key)
      @format_cell = format_cell || ->(_, value) { value.to_s }
      @view = GPUI.state(project(snapshot(rows), "", {}.freeze, nil))
    end

    def query = @view.value.query
    def order = @view.value.order
    def count = @view.value.visible.size
    def total = @view.value.rows.size

    def selected
      view = @view.value
      view.visible.fetch(view.index.value) if view.index
    end

    def selected_key = selected&.fetch(@key)

    def select(key)
      view = @view.value
      index = view.visible.index { |row| row[@key].eql?(key) }
      raise KeyError, "unknown visible key" unless index

      view.index.value = index
    end

    def replace(rows)
      refresh(rows: snapshot(rows))
    end

    def revision
      @view.value # Subscribe revision-only readers to committed projections.
      @view.version
    end

    def update(row)
      apply(update: [row])
    end

    def apply(insert: [], update: [], delete: [], revision: nil)
      raise TypeError, "expected integer revision" unless revision.nil? || revision.is_a?(Integer)
      return false if revision && revision != self.revision
      raise TypeError, "expected key array" unless delete.is_a?(Array)

      additions = snapshot(insert)
      replacements = snapshot(update)
      delete.each { |key| check_key(key) }
      keys = (additions + replacements).map { |row| row[@key] } + delete
      return false if keys.empty?
      raise ArgumentError, "duplicate or conflicting key" unless keys.uniq.size == keys.size

      records = @view.value.rows.to_h { |row| [row[@key], row] }
      replacements.each do |row|
        key = row[@key]
        raise KeyError, "unknown row" unless records.key?(key)

        records[key] = row
      end
      delete.each { |key| records.delete(key) { raise KeyError, "unknown row" } }
      additions.each do |row|
        raise ArgumentError, "duplicate key" if records.key?(row[@key])

        records[row[@key]] = row
      end
      refresh(rows: records.values.freeze)
      true
    end

    def search(text)
      raise TypeError, "expected String query" unless text.is_a?(String)

      refresh(query: text.strip.freeze)
    end

    def sort_by(column, direction: :asc, append: false)
      check_column(column)
      raise ArgumentError, "expected :asc or :desc" unless %i[asc desc].include?(direction)
      raise ArgumentError, "expected boolean append" unless [true, false].include?(append)

      criteria = append ? order.dup : {}
      criteria[column] = direction
      refresh(order: criteria.freeze)
    end

    def reset
      refresh(query: "", order: {}.freeze)
    end

    def render(ui, height:, widths:, alignments:, focus_key:, &activate)
      view = @view.value
      ui.column(gap: 2) do |panel|
        panel.row(style: GPUI.style(padding_x: 1)) do |head|
          @headers.each_with_index do |name, column|
            direction = view.order[column]
            arrow = direction == :asc ? "↑" : "↓"
            caption = direction ? "#{name} #{arrow}#{view.order.keys.index(column) + 1}" : name
            width = widths&.fetch(column)
            style = GPUI.style(width: width || 0, min_width: width || 0, grow: width ? 0 : 1,
                               padding_x: 4, padding_y: 4, radius: 2, truncate: true,
                               text_align: alignments&.fetch(column) || :left)
            key = BoundFocus.new(:grid_header, [focus_key || self, column])
            head.button(caption, style:, focus_key: key, tooltip: "Sort by #{name}; previous columns break ties") do
              next unless @view.value.equal?(view)

              first = view.order.keys.first == column
              primary = first && direction == :asc ? :desc : :asc
              refresh(order: { column => primary }.merge(view.order.except(column)).freeze)
            end
          end
        end
        if view.visible.empty?
          panel.text(view.rows.empty? ? "No records" : "No matches")
        else
          panel.virtual_table(view.model, height:, widths:, alignments:, focus_key:, selected: view.index,
                              show_header: false) do |index|
            next unless @view.value.equal?(view)

            row = view.visible.fetch(index)
            view.index.value = index if view.index.value != index || view.index.version.zero?
            activate&.call(row)
          end
        end
      end
    end

    private

    def check_column(column)
      raise IndexError, "invalid column" unless column.is_a?(Integer) && column.between?(0, headers.size - 1)

      column
    end

    def check_key(key)
      unless key.is_a?(Integer) || (key.is_a?(String) && !key.strip.empty?)
        raise ArgumentError, "expected integer or nonempty string key"
      end
    end

    def snapshot(rows)
      raise TypeError, "expected row array" unless rows.is_a?(Array)

      seen = {}
      rows.map do |cells|
        raise ArgumentError, "incorrect cell count" unless cells.is_a?(Array) && cells.length == headers.size

        key = cells[@key]
        check_key(key)
        raise ArgumentError, "duplicate key" if seen.key?(key)

        seen[key] = true
        cells.map do |value|
          case value
          when String then value.dup.freeze
          when Integer then value
          when Float
            raise ArgumentError, "non-finite value" unless value.finite?

            value
          else raise ArgumentError, "expected text or numeric cells"
          end
        end.freeze
      end.freeze
    end

    def refresh(rows: @view.value.rows, query: self.query, order: self.order)
      previous = @view.value
      same_rows = rows.equal?(previous.rows)
      same_order = order == previous.order && order.keys == previous.order.keys
      return if same_rows && same_order && query == previous.query

      # A filtered-out selection should return when the query clears, unless
      # keyboard navigation or an explicit selection changed the fallback.
      preferred = previous.preferred
      preferred = selected_key if !preferred || previous.index&.version.to_i.positive?
      @view.value = project(rows, query, order, preferred, ordered: same_rows && same_order ? previous.ordered : nil,
                            lookup: same_rows ? previous.lookup : nil)
    end

    # Sort distinct values rather than comparing decorated rows for every pair.
    # group_by keeps ties stable; process the most significant column last.
    def sorted(rows, order)
      order.to_a.reverse_each do |column, direction|
        groups = rows.group_by do |row|
          value = row[column]
          case value
          when String then value.downcase
          when Float then value == value.to_i ? value.to_i : value
          else value
          end
        end
        numbers, names = groups.keys.partition { |value| value.is_a?(Numeric) }
        keys = numbers.sort!.concat(names.sort!)
        keys.reverse! if direction == :desc
        rows = keys.flat_map { |key| groups.fetch(key) }
      end
      rows.freeze
    end

    def project(rows, query, order, preferred, ordered: nil, lookup: nil)
      ordered ||= sorted(rows, order)
      term = query.downcase
      visible = if term.empty?
                  ordered
                elsif term.include?("\0")
                  ordered.select { |row| row.any? { |v| v.to_s.downcase.include?(term) } }
                else
                  # An internal separator prevents matches spanning cell boundaries.
                  lookup ||= rows.to_h { |row| [row[@key], row.join("\0").downcase.freeze] }.freeze
                  ordered.select { |row| lookup.fetch(row[@key]).include?(term) }
                end.freeze
      offset = visible.index { |row| row[@key] == preferred } if preferred
      if preferred && !offset && (term.empty? || rows.none? { |row| row[@key] == preferred })
        preferred = nil
      end
      index = GPUI.state(offset || 0) unless visible.empty?
      model = TableModel.new(headers, count: visible.size) do |i|
        visible.fetch(i).each_with_index.map { |value, column| @format_cell.call(column, value) }
      end
      View.new(rows, query, order, ordered, lookup, visible, index, model, preferred)
    end
  end

  class Builder
    def data_grid(grid, height: 320, widths: nil, alignments: nil, focus_key: nil, &activate)
      raise TypeError, "expected DataGrid" unless grid.is_a?(DataGrid)

      table_columns(height, grid.headers.size, widths, alignments)
      grid.render(self, height:, widths:, alignments:, focus_key: normalize_focus_key(focus_key), &activate)
    end
  end
end
