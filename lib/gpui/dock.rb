# frozen_string_literal: true

module GPUI
  class Dock
    attr_reader :pane_count

    def initialize(panes)
      unless panes.is_a?(Array) && panes.size.between?(1, 65_535) &&
             panes.all? { |tabs| tabs.is_a?(Array) && tabs.all? { |s| s.is_a?(String) && !s.empty? } }
        raise ArgumentError, "expected panes of nonempty tab names"
      end
      names = panes.flatten
      raise ArgumentError, "duplicate tab" unless names.uniq.size == names.size

      @pane_count = panes.size
      @panes = panes.map { |tabs| tabs.map { |s| s.dup.freeze }.freeze }
      @active = @panes.map(&:first)
    end

    def tabs(pane)
      raise IndexError, "invalid pane" unless pane.is_a?(Integer) && pane.between?(0, pane_count - 1)

      @panes.fetch(pane)
    end

    def active(pane)
      tabs(pane)
      @active.fetch(pane)
    end

    def select(name)
      pane = locate(name)
      @active[pane] = tabs(pane).fetch(tabs(pane).index(name))
    end

    def move(name, to:, at: nil)
      from = locate(name)
      source = tabs(from).dup
      item = source.delete(name)
      target = from == to ? source : tabs(to).dup
      at = target.size if at.nil?
      raise IndexError, "invalid insertion index" unless at.is_a?(Integer) && at.between?(0, target.size)

      target.insert(at, item)
      @panes[from] = source.freeze
      @panes[to] = target.freeze
      @active[from] = source.first if @active[from] == item
      @active[to] = item
    end

    private

    def locate(name)
      @panes.index { |pane| pane.include?(name) } || raise(KeyError, "unknown tab")
    end
  end

  DockTab = Data.define(:model, :pane, :index, :name, :style) do
    def click(_event = nil)
      model.select(name) if name
    end
  end

  class Builder
    def dock(model, gap: 6)
      raise TypeError, "expected Dock" unless model.is_a?(Dock)
      raise ArgumentError, "dock requires a block" unless block_given?

      grid(columns: model.pane_count, gap:) do |grid|
        model.pane_count.times do |pane|
          grid.column(gap:) do |body|
            body.row(gap:) { |bar| bar.tab_strip(model, pane) }
            name = model.active(pane)
            yield body, name if name
          end
        end
      end
    end

    protected

    def tab_strip(model, pane)
      names = model.tabs(pane)
      (names + [nil]).each_with_index do |name, index|
        append(DockTab.new(model, pane, index, name, @button_style))
      end
    end
  end

  class Session
    def drop(id, name, pane, index)
      model = @docks.fetch(id)
      index -= 1 if index == model.tabs(pane).size && model.tabs(pane).include?(name)
      model.move(name, to: pane, at: index)
      snapshot
    end

    private

    def encode_tab(node)
      model = node.model
      id = register_button(:dock, [model, node.pane, node.name], node)
      @docks[model.object_id] = model
      { kind: :dock_tab, dock: model.object_id, pane: node.pane, index: node.index, name: node.name,
        active: !node.name.nil? && model.active(node.pane) == node.name, style: node.style.pixels, id: }
    end
  end

  def self.dispatch_drop(window, *args)
    @windows.fetch(window).drop(*args)
  rescue Exception => error # Preserve the Ruby exception across the native loop.
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_drop
end
