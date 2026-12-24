# frozen_string_literal: true

require_relative "list_state"
require_relative "viewports"
require_relative "uniform"

module GPUI
  VirtualList = Data.define(:count, :height, :width, :row_height, :alignment, :scroll_to, :scroll_revision,
                            :on_scroll, :button_style, :render, :focus_key, :item_key, :settings)

  class Builder
    def list(count: nil, state: nil, height: 320, width: nil, alignment: nil, sizing: :auto, scroll_to: nil,
             scroll_revision: 0, on_scroll: nil, focus_key: nil, item_key: nil, &render)
      raise ArgumentError, "expected :auto or :infer" unless %i[auto infer].include?(sizing)
      unless state.nil?
        raise TypeError, "expected a ListState" unless state.is_a?(ListState)
        raise ArgumentError, "count differs from ListState" unless count.nil? || count == state.item_count
        raise ArgumentError, "alignment differs from ListState" unless alignment.nil? || alignment == state.alignment

        count = state.item_count
        alignment = state.alignment
      end
      alignment = :top if alignment.nil?
      append_list(count, height, width, nil, alignment, scroll_to, scroll_revision, on_scroll,
                  render, focus_key, item_key, settings: ListSettings.new(state, sizing))
    end

    private

    def append_list(count, height, width, row_height, alignment, scroll_to, scroll_revision, on_scroll,
                    render, focus_key, item_key, settings: nil)
      raise ArgumentError, "expected a list item block" unless render
      raise TypeError, "expected an item key callback" unless item_key.nil? || item_key.is_a?(Proc)

      # GPUI ListState allocates a position record per item; UniformList does not.
      max_count = row_height ? 10_000_000 : 100_000
      raise ArgumentError, "invalid list count" unless count.is_a?(Integer) && count.between?(0, max_count)
      unless height.is_a?(Integer) && height.between?(1, 4096) && (row_height == :auto || height <= 512 * (row_height || 8))
        raise ArgumentError, "expected list height in 1..4096 and up to 512 visible rows"
      end
      unless width.nil? || (width.is_a?(Integer) && width.between?(1, 65_535))
        raise ArgumentError, "expected list width in 1..65535"
      end
      raise ArgumentError, "expected :top or :bottom" unless %i[top bottom].include?(alignment)
      raise TypeError, "expected a scroll callback" unless on_scroll.nil? || on_scroll.is_a?(Proc)
      unless scroll_to.nil? || (scroll_to.is_a?(Integer) && scroll_to.between?(0, count - 1))
        raise IndexError, "scroll target outside list"
      end

      unless scroll_revision.is_a?(Integer) && scroll_revision.between?(0, (1 << 64) - 1)
        raise ArgumentError, "expected unsigned 64-bit scroll_revision"
      end

      append(VirtualList.new(count, height, width, row_height, alignment, scroll_to, scroll_revision,
                             on_scroll, @button_style, render, normalize_focus_key(focus_key), item_key, settings))
    end
  end

  class Session
    # Normal buttons are indexed from zero. Lazy buttons receive non-recycled
    # tokens, so events from a retired row cannot activate another control.
    FIRST_LIST_BUTTON = 1 << 30
    private_constant :FIRST_LIST_BUTTON

    class ListFrame
      attr_reader :node, :owner, :dependencies, :buttons, :items, :pointers, :paint_hooks, :prepaint_values

      attr_reader :inputs, :input_states, :actions, :text_probes, :image_stores, :scrolls

      attr_reader :parent, :route

      def initialize(node, owner, focus, repeated, registry, parent = nil, route = nil)
        @route = route
        @registry = registry
        @parent = parent
        @node = node
        @repeated = repeated
        @owner = owner
        @dependencies = {}
        @buttons = {}
        @inputs = {}
        @image_stores = {}
        @scrolls = {}
        @input_states = {}
        @actions = {}
        @text_probes = {}
        @pointers = {}
        @paint_hooks = {}
        @prepaint_values = {}
        @items = {}
        @rows = {}
        @focus = focus
        @tokens = {}
        @previous_focus = {}
        @previous_tokens = {}
      end

      def commit
        @registry.commit(self)
      end

      def reset
        @registry.suspend(self)
        @previous_focus, @focus = @focus, {}
        @previous_tokens, @tokens = @tokens, {}
        @dependencies.clear
        @buttons.clear
        @inputs.clear
        @image_stores.clear
        @scrolls.clear
        @input_states.clear
        @actions.clear
        @text_probes.clear
        @pointers.clear
        @paint_hooks.clear
        @prepaint_values.clear
        @items.clear
        @rows.clear
      end

      # GPUI discards measurement-only elements and renders visible rows again.
      # Preserve the last painted draw's identities, not the temporary actions.
      def measurement_checkpoint
        focus, tokens, dependencies = @previous_focus, @previous_tokens, @dependencies
        # Keep only caller-supplied keys for duplicate checks across batches.
        # Default integer keys are already unique by construction.
        keys = @rows if @node.item_key && !@items.key?(@node.count - 1)
        @rows = {} if keys
        @dependencies = {}
        reset
        @rows = keys if keys
        @previous_focus, @previous_tokens, @dependencies = focus, tokens, dependencies
        nil
      end

      # A click can reorder records without changing their count. Never
      # transfer its focus if visible unkeyed records look identical.
      def focus_after(activated)
        if @buttons.key?(activated)
          target = @tokens.key(activated)
          row, labels, key = target
          repeated_row = @node.is_a?(VirtualList) && !@node.item_key && @tokens.each_key.any? do |other, text, action|
            other != row && text == labels && action == key
          end
          @focus.delete(target) if @repeated || key.count > 1 || repeated_row
        end
        @focus
      end

      def claim(row, index)
        raise ArgumentError, "duplicate item key" if @rows.key?(row) && @rows[row] != index

        @rows[row] = index
      end

      # Only a repaint of the same frame may reuse its callback token.
      # A rebuilt frame inherits focus but never an old action.
      def register(key, button)
        id = @tokens[key] = @previous_tokens[key] || yield
        @buttons[id] = button
        @focus[key] = @previous_focus[key] || id
        [id, @focus[key]]
      end

      # Share the bounded current/previous identity maps, not the callbacks.
      # Four-part visual keys cannot alias a three-part button identity.
      def visual(row, kind, name, occurrence)
        key = [row, kind, name, occurrence]
        if @focus.key?(key)
          raise ArgumentError, "duplicate text id" if kind == :text
          raise ArgumentError, "duplicate custom element key" if kind == :custom_element
          raise ArgumentError, "duplicate accessible wrapper ID" if kind == :accessible

          raise ArgumentError, "duplicate image cache key: #{name}"
        end
        @focus[key] = yield(@previous_focus[key])
      end
    end
    private_constant :ListFrame

    # GPUI can ask for a measurement before requesting its visible range. Keep
    # both on the same draw, and retire all callbacks at the next draw.
    def list_items(id, generation, first, limit, fresh = true)
      return "[]" unless generation == @table_generation && !retired_viewport?(id)

      raise "recursive list request" if @rendering_items

      begin
        @rendering_items = true
        render_list_items(id, first, limit, fresh)
      ensure
        @rendering_items = false
      end
    end

    private def render_list_items(id, first, limit, fresh)
      view = checked_list(id, first, limit)
      raise IndexError, "list batch too large" if limit - first > 1024

      view.reset if fresh
      items = track_reads(view.dependencies) do
        (first...limit).map do |index|
          view.items[index] ||= begin
            if view.node.row_height && view.items.size >= 2048
              raise IndexError, "too many uniform rows in a single list draw"
            end

            key = view.node.item_key ? normalize_focus_key(view.node.item_key.call(index)) : index
            raise ArgumentError, "item key cannot be nil" if key.nil?

            view.claim(key, index)
            row = Builder.new(view.node.button_style)
            view.node.render.call(row, index)
            raise ArgumentError, "list item must contain one element" unless row.children.one?

            identity = view.node.item_key ? key : [index, view.node.count]
            encode_list_item(row.children.first, view, identity, viewports: true)
          end
        end
      end
      payload = JSON.generate(items)
      @image_stores.publish(view)
      @scrolls.publish(view)
      subscribe if @active
      payload
    rescue StandardError
      # A partial batch was never mounted. Do not retain its callbacks or keys.
      view&.reset
      @image_stores.publish(view) if view
      @scrolls.publish(view) if view
      raise
    end

    def list_scroll(id, generation, first, limit, scrolled = false, following = false)
      return JSON.generate(patch: []) unless generation == @table_generation && !retired_viewport?(id)

      node = checked_list(id, first, limit).node
      handler = node.settings&.state&.send(:scroll_handler) unless node.row_height
      return JSON.generate(patch: []) unless node.on_scroll || handler

      in_window do
        node.on_scroll&.call(first, limit)
        handler&.call(ListScrollEvent.new(first...limit, node.count, scrolled, following))
      end
      update(nil)
    end

    private

    def checked_list(id, first, limit)
      raise IndexError, "invalid list" unless id.is_a?(Integer) && id >= 0

      view = @lists.fetch(id)
      raise IndexError, "invalid list" unless view.node.is_a?(VirtualList)
      unless first.is_a?(Integer) && limit.is_a?(Integer) && first >= 0 && limit.between?(first, view.node.count)
        raise IndexError, "invalid list range"
      end

      view
    end

    def button_for(id)
      raise IndexError, "invalid button" unless id.is_a?(Integer) && id >= 0
      if id < FIRST_LIST_BUTTON
        raise IndexError, "unknown button" if id >= @action_slots.next_slot

        return @buttons[id]
      end

      @lists.each do |list|
        button = list.buttons[id]
        return button if button
      end
      nil
    end

    def register_viewport(node, key)
      state = node.settings.state if node.is_a?(VirtualList) && !node.row_height
      return nested_viewport(node, key, state) if @lazy_visuals

      owner = @focus_slots.register(:viewport, state ? [key, state] : key)
      view = ListFrame.new(node, owner, @list_focus.fetch(owner, {}), key.count > 1, @lists)
      @image_stores.viewport(view)
      @lists.add(view)
    end

    def encode_list(node, controls = @controls)
      controls.add(node.row_height ? :uniform_list : :list, node) do |key|
        id = register_viewport(node, key)
        wire = { kind: :list, id:, owner: @lists[id].owner, generation: @table_generation, count: node.count,
                 height: node.height, width: node.width, row_height: node.row_height, alignment: node.alignment,
                 scroll_to: node.scroll_to, scroll_revision: node.scroll_revision, on_scroll: !node.on_scroll.nil? }
        unless node.row_height
          if node.settings.state
            wire[:variable] = encode_list_state(node, id)
            wire[:on_scroll] = true if node.settings.state.send(:scroll_handler)
          elsif node.settings.sizing == :infer
            wire[:sizing] = :infer
          end
        end
        wire[:uniform] = encode_uniform(node, id) if node.row_height && node.settings
        wire
      end
    end

    def next_list_token
      @next_list_button ||= FIRST_LIST_BUTTON
      id = @next_list_button
      raise RangeError, "list identity limit reached" if id >= FIRST_AUXILIARY_ACTION

      @next_list_button += 1
      id
    end

    LazyVisuals = Data.define(:view, :row, :images, :viewports)
    private_constant :LazyVisuals

    def lazy_visual_id(kind, key = nil)
      context = @lazy_visuals
      occurrence = context.images[[kind, key]] += 1
      context.view.visual(context.row, kind, key, occurrence) { |token| token || next_list_token }
    end

    def register_input(node)
      key = node.state.object_id
      if @inputs.key?(key) || @lists.any? { |view| view.input_states.key?(key) }
        raise ArgumentError, "duplicate input state"
      end

      if @lazy_visuals
        view = @lazy_visuals.view
        id = lazy_visual_id(:input, key)
        view.input_states[key] = true
        view.inputs[id] = node
      else
        id = key
        @inputs[id] = node
      end
      id
    end

    def input_for(id)
      return @inputs[id] if @inputs.key?(id)

      @lists.each do |view|
        return view.inputs[id] if view.inputs.key?(id)
      end
      nil
    end

    def pointer_handlers(id)
      return @pointers[id] unless Integer === id && id >= FIRST_LIST_BUTTON

      @lists.each do |view|
        handlers = view.pointers[id]
        return handlers if handlers
      end
      nil
    end

    def register_pointer(handlers)
      return @pointers.register(handlers) unless @lazy_visuals

      id = next_list_token
      @lazy_visuals.view.pointers[id] = handlers
      id
    end

    def lazy_text_id(name)
      id = @lazy_visuals.view.visual(@lazy_visuals.row, :text, name, 0) do |token|
        token = next_list_token while !token || @text_callbacks.key?("lazy-text:#{token}")
        token
      end
      "lazy-text:#{id}"
    end

    def lazy_image_id(image)
      name = image[:cache] || image.fetch(:path)
      occurrence = image[:cache] ? 0 : (@lazy_visuals.images[name] += 1)
      id = @lazy_visuals.view.visual(@lazy_visuals.row, :image, name, occurrence) do |token|
        token = next_list_token while !token || @image_cache_keys.key?([:image, "lazy-image:#{token}"])
        token
      end
      image[:cache] = "lazy-image:#{id}" if image[:cache]
      id
    end

    def encode_list_item(node, view, row, visual_row: row, viewports: false)
      previous = @lazy_visuals
      @lazy_visuals = LazyVisuals.new(view, visual_row, Hash.new(0), viewports)
      controls = ControlScope.new
      # Without a model key, a changed record caption must not silently move
      # keyboard activation to another record with an identical action label.
      labels = [] if view.node.is_a?(VirtualList) && !view.node.item_key
      mount = lambda do |button, key|
        id, focus = view.register([row, labels, key], button) { next_list_token }
        wire = encode_button(button, id) { |tip| encode_lazy_child(tip, controls, nil, &mount) }
        wire.merge(focus_key: "lazy-button:#{focus}")
      end
      @image_stores.collect(view) do
        wire = encode_lazy_child(node, controls, labels, &mount)
        controls.finish
        wire
      end
    ensure
      @lazy_visuals = previous
    end

    def encode_lazy_child(node, controls, labels, &mount)
      case node
      when VirtualList then encode_list(node, controls)
      when ContainerQuery then encode_container_query(node, controls)
      when Button
        controls.add(:button, node) { |key| mount.call(node, key) }
      when ScrollArea
        encode_scroll(node.layout, node) { |child| encode_lazy_child(child, controls, labels, &mount) }
      when ScrollMarker
        encode_scroll_marker(node) { |child| encode_lazy_child(child, controls, labels, &mount) }
      when Layout
        if %i[scroll scroll_x scroll_both].include?(node.kind)
          return encode_scroll(node) { |child| encode_lazy_child(child, controls, labels, &mount) }
        end
        raise ArgumentError, "unsupported lazy layout" unless %i[row column grid center].include?(node.kind)

        children = node.children.map { |child| encode_lazy_child(child, controls, labels, &mount) }
        encode(node.with(children: [])).merge(children:)
      when Interactive
        child = encode_lazy_child(node.child, controls, labels, &mount)
        target = PressTarget.new(node.focus_key, node.handlers.values.first)
        controls.add(:surface, target) do |key|
          slot = lazy_visual_id(:surface, key)
          encode_surface(node, node.handlers[:release_out] && slot, child:, slot:)
        end
      when Div
        encode_div(node) { |child| encode_lazy_child(child, controls, labels, &mount) }
      when Sprite
        node.to_h.merge(kind: :sprite, id: lazy_visual_id(:sprite))
      when TabGroup
        { kind: :tab_group, tab_index: node.tab_index, child: encode_lazy_child(node.child, controls, labels, &mount) }
      when Accessible
        key = node.a11y.metadata[:id]
        context = @lazy_visuals
        id = if key
               context.view.visual(context.row, :accessible, key, 0) { |old| old || next_list_token }
             else
               lazy_visual_id(:accessible)
             end
        { kind: :accessible, id:, a11y: accessible_metadata(node.a11y),
          child: encode_lazy_child(node.child, controls, labels, &mount) }
      when CustomElement
        context = @lazy_visuals
        id = context.view.visual(context.row, :custom_element, node.key, 0) { |old| old || next_list_token }
        register_paint(node).merge(kind: :custom_element, id:, style: node.style.pixels)
      when Image, ImageBytes
        encode(node) { |panel| encode_lazy_child(panel, controls, nil, &mount) }
      when TextLayout
        labels << node.content if labels
        encode_text_layout(node.with(id: lazy_text_id(node.id)))
      when InteractiveText
        labels << node.content if labels
        encode_interactive_text(node) { |tip| encode_lazy_child(tip, controls, nil, &mount) }
      when Text, RichText, Canvas, MeasuredCanvas, PixelSurface, NativePixelSurface, CachedImage, Input, Svg
        labels << node.content if labels && node.is_a?(Text)
        labels << node.spans.map(&:content) if labels && node.is_a?(RichText)
        encode(node)
      else
        raise ArgumentError, "lazy content supports layouts, divs, interactive surfaces, text, images, canvas and buttons"
      end
    end
  end

  def self.dispatch_list_items(route, id, generation, first, limit, fresh)
    @windows.fetch(route).list_items(id, generation, first, limit, fresh)
  rescue Exception => error # Preserve the original Ruby error across the native loop.
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_list_items

  def self.dispatch_list_scroll(route, id, generation, first, limit, scrolled, following)
    @windows.fetch(route).list_scroll(id, generation, first, limit, scrolled, following)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_list_scroll
end
