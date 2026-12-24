# frozen_string_literal: true

module GPUI
  class TableModel
    attr_reader :headers, :page_count, :count

    def initialize(headers, count:, page_size: 20, &reader)
      raise ArgumentError, "expected nonempty string headers" unless headers.is_a?(Array) && !headers.empty? && headers.all?(String)
      raise ArgumentError, "invalid row count" unless count.is_a?(Integer) && count >= 0
      raise ArgumentError, "invalid page size" unless page_size.is_a?(Integer) && page_size.positive?
      raise ArgumentError, "expected row reader" unless reader

      @headers = headers.map { |header| header.dup.freeze }.freeze
      @count = count
      @page_size = page_size
      @page_count = [count.ceildiv(page_size), 1].max
      @page = GPUI.state(0)
      @reader = reader
    end

    def page
      @page.value
    end

    def page=(index)
      raise IndexError, "invalid page" unless index.is_a?(Integer) && index.between?(0, page_count - 1)

      @page.value = index
    end

    def each_visible
      first = page * @page_size
      each_range(first, [first + @page_size, @count].min) { |i, cells| yield i, cells }
    end

    def each_range(first, limit)
      raise IndexError, "invalid row range" unless first >= 0 && limit.between?(first, @count)

      (first...limit).each do |index|
        cells = @reader.call(index)
        unless cells.is_a?(Array) && cells.size == headers.size && cells.all?(String)
          raise ArgumentError, "row #{index} must contain #{headers.size} strings"
        end
        yield index, cells
      end
      nil
    end
  end

  VirtualTable = Data.define(:model, :height, :selected, :activation, :widths, :alignments, :focus_key, :show_header)

  class Tree
    def initialize(roots, &loader)
      raise ArgumentError, "expected a child loader" unless loader

      @loader = loader
      @children = {}
      @positions = {}
      register([], roots)
      @expanded = GPUI.state({})
      @leaf_revision = GPUI.state(0)
      @visible = GPUI.computed { segments(@expanded.value) }
    end

    def each_visible
      ranges = @visible.value
      ranges.last.first.times { |i| yield *entry(ranges, i) } unless ranges.empty?
      nil
    end

    def virtual_rows(title, &select)
      ranges = @visible.value
      count = ranges.empty? ? 0 : ranges.last.first
      model = TableModel.new([title], count:) { |i| [label(*entry(ranges, i))] }
      activate = lambda do |index|
        next unless @visible.value.equal?(ranges)

        path, = entry(ranges, index)
        select&.call(path) if toggle(path) == :leaf
      end
      [model, activate]
    end

    def label(path, status)
      marker = { expanded: "-", collapsed: "+", leaf: " " }.fetch(status)
      "#{'  ' * (path.size - 1)}#{marker} #{path.last}"
    end

    def toggle(path)
      raise KeyError, "unknown path" unless path.is_a?(Array)

      offset = @positions[path[0...-1]]&.fetch(path.last, nil)
      raise KeyError, "unknown path" unless offset

      path = path.map { |part| part.dup.freeze }.freeze
      return :leaf if @children[path] == []
      if !@children.key?(path) && register(path, @loader.call(path)).empty?
        @leaf_revision.value += 1
        return :leaf
      end

      expanded = @expanded.value
      if expanded[path]
        @expanded.value = expanded.except(path)
        :collapsed
      else
        @expanded.value = expanded.merge(path => offset)
        :expanded
      end
    end

    private

    def register(path, items)
      children = names(items)
      @positions[path] = children.each_with_index.to_h
      @children[path] = children
    end

    # Only expanded branches split contiguous sibling ranges. The first field
    # is the exclusive global end index for binary search in the viewport.
    def segments(expanded)
      branches = expanded.keys.group_by { |path| path[0...-1] }
      branches.each_value { |paths| paths.sort_by! { |path| expanded.fetch(path) } }
      ranges = []
      pending = [[[], 0]]
      count = 0
      until pending.empty?
        parent, first = pending.pop
        branch = branches[parent]&.shift
        limit = branch ? expanded.fetch(branch) + 1 : @children.fetch(parent).size
        count += limit - first
        ranges << [count, parent, limit] if limit > first
        pending.push([parent, limit], [branch, 0]) if branch
      end
      ranges
    end

    def entry(ranges, index)
      # Discovering a leaf changes its glyph in every view, not the row layout.
      @leaf_revision.value
      stop, parent, limit = ranges.bsearch { |last,| last > index }
      name = @children.fetch(parent).fetch(limit - (stop - index))
      path = (parent + [name]).freeze
      status = @expanded.value[path] ? :expanded : :collapsed
      [path, @children[path] == [] ? :leaf : status]
    end

    def names(items)
      unless items.is_a?(Array) && items.all? { |s| s.is_a?(String) && !s.strip.empty? } && items.uniq.size == items.size
        raise ArgumentError, "expected unique nonempty child names"
      end

      items.map { |name| name.dup.freeze }.freeze
    end
  end

  class Builder
    def choice(label, selected, items:)
      validate_form_label(label)
      raise TypeError, "expected string state" unless selected.is_a?(State) && selected.value.is_a?(String)
      raise TypeError, "expected string items" unless items.is_a?(Array) && items.all?(String)
      raise ArgumentError, "invalid choices" if items.any? { |item| item.strip.empty? } || items.uniq.size != items.size
      raise ArgumentError, "selection not in choices" unless items.include?(selected.value)

      row(gap: 6) do |bar|
        bar.text(label)
        items.each do |item|
          name = item.dup.freeze
          key = BoundFocus.new(:choice, [selected, name])
          bar.button(name == selected.value ? "[#{name}]" : name, focus_key: key) { selected.value = name }
        end
      end
    end

    def stepper(label, value, min:, max:, step: 1)
      validate_form_label(label)
      raise TypeError, "expected integer state" unless value.is_a?(State) && value.value.is_a?(Integer)
      raise TypeError, "expected integer bounds and step" unless [min, max, step].all?(Integer)
      raise ArgumentError, "step must be positive" unless step.positive?
      raise ArgumentError, "value outside bounds" unless value.value.between?(min, max)

      row(gap: 6) do |bar|
        bar.text("#{label}: #{value.value}")
        bar.button("-", focus_key: BoundFocus.new(:decrement, value)) { value.value = (value.value - step).clamp(min, max) }
        bar.button("+", focus_key: BoundFocus.new(:increment, value)) { value.value = (value.value + step).clamp(min, max) }
      end
    end

    def progress(label, ratio, width: 180)
      validate_form_label(label)
      raise TypeError, "expected numeric ratio" unless ratio.is_a?(Integer) || ratio.is_a?(Float)
      raise ArgumentError, "ratio outside 0..1" unless ratio.finite? && ratio.between?(0, 1)
      raise ArgumentError, "invalid progress width" unless width.is_a?(Integer) && width.between?(1, 65_535)

      column(gap: 3) do |bar|
        bar.text("#{label}: #{(ratio * 100).round}%")
        bar.canvas(width:, height: 6) do |track|
          track.rect(0, 0, width, 6, fill: "#b8bec6")
          track.rect(0, 0, width * ratio, 6, fill: "#265fa8") if ratio.positive?
        end
      end
    end

    def virtual_table(model, height: 320, selected: nil, widths: nil, alignments: nil, focus_key: nil,
                      show_header: true, &activation)
      raise TypeError, "expected TableModel" unless model.is_a?(TableModel)
      raise ArgumentError, "invalid show_header" unless [true, false].include?(show_header)

      unless selected.nil?
        raise TypeError, "expected integer state" unless selected.is_a?(State) && selected.value.is_a?(Integer)
        raise IndexError, "invalid selected row" unless selected.value.between?(0, model.count - 1)
      end

      widths, alignments = table_columns(height, model.headers.size, widths, alignments)
      append(VirtualTable.new(model, height, selected, activation, widths, alignments, normalize_focus_key(focus_key), show_header))
    end

    def virtual_tree(model, title: "Name", height: 320, &select)
      raise TypeError, "expected Tree" unless model.is_a?(Tree)

      rows, activate = model.virtual_rows(title, &select)
      virtual_table(rows, height:, &activate)
    end

    def tree(model, &select)
      raise TypeError, "expected Tree" unless model.is_a?(Tree)

      column do |list|
        model.each_visible do |path, status|
          list.button(model.label(path, status), focus_key: BoundFocus.new(:branch, [model, path])) do
            select&.call(path) if model.toggle(path) == :leaf
          end
        end
      end
    end

    def checkbox(label, checked)
      raise TypeError, "expected String label" unless label.is_a?(String)
      raise TypeError, "expected boolean state" unless checked.is_a?(State) && [true, false].include?(checked.value)

      button("#{checked.value ? '[x]' : '[ ]'} #{label}", focus_key: BoundFocus.new(:checkbox, checked)) do
        checked.value = !checked.value
      end
    end

    def tabs(labels, active)
      raise TypeError, "expected string labels" unless labels.is_a?(Array) && labels.all?(String)
      raise TypeError, "expected integer state" unless active.is_a?(State) && active.value.is_a?(Integer)
      raise IndexError, "invalid tab" unless active.value.between?(0, labels.size - 1)

      row do |bar|
        labels.each_with_index do |label, i|
          key = BoundFocus.new(:tab, [active, label.dup.freeze])
          bar.button(active.value == i ? "[#{label}]" : label, focus_key: key) { active.value = i }
        end
      end
    end

    def table(model, &select)
      column do |grid|
        grid.row { |line| model.headers.each { |h| line.text(h, weight: :bold) } }
        model.each_visible do |index, cells|
          grid.row do |line|
            cells.each { |cell| line.text(cell) }
            line.button("Select") { select.call(index) } if select
          end
        end
        if model.page_count > 1
          grid.row do |nav|
            nav.button("Previous") { model.page -= 1 } if model.page.positive?
            nav.text("#{model.page + 1}/#{model.page_count}")
            nav.button("Next") { model.page += 1 } if model.page + 1 < model.page_count
          end
        end
      end
    end

    private

    def table_columns(height, count, widths, alignments)
      raise ArgumentError, "invalid viewport height" unless height.is_a?(Integer) && height.between?(1, 8192)

      widths = column_options(:widths, widths, count) do |width|
        width.nil? || (width.is_a?(Integer) && width.between?(1, 65_535))
      end
      alignments = column_options(:alignments, alignments, count) do |alignment|
        %i[left center right].include?(alignment)
      end
      [widths, alignments]
    end

    def column_options(name, options, count)
      return if options.nil?
      raise TypeError, "expected array for #{name}" unless options.is_a?(Array)
      raise ArgumentError, "expected #{count} #{name}" unless options.size == count
      raise ArgumentError, "invalid column #{name}" unless options.all? { |value| yield value }

      options.dup.freeze
    end

    def validate_form_label(label)
      raise TypeError, "expected String label" unless label.is_a?(String)
      raise ArgumentError, "expected visible label" if label.strip.empty?
    end
  end
end
