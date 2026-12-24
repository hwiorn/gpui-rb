# frozen_string_literal: true

module GPUI
  class Session
    # Roots use the original dense indices. Nested routes share the monotonically
    # allocated lazy token space and are only directly addressable while mounted.
    NestedRoute = Struct.new(:id, :focus, :command)
    private_constant :NestedRoute

    class Viewports
      include Enumerable

      def initialize(&retire)
        @retire = retire
        @roots = []
        @nested = {}
        @children = {}
        @pending = {}
      end

      def each(&block)
        return enum_for(:each) unless block

        @roots.each(&block)
        @nested.each_value(&block)
      end

      def empty? = @roots.empty?
      def [](id) = id >= FIRST_LIST_BUTTON ? @nested[id] : @roots[id]
      def fetch(id) = self[id] || raise(IndexError, "invalid viewport")

      def clear
        @roots.clear
        @nested.clear
        @children.clear
        @pending.clear
      end

      def add(view)
        @roots << view
        @roots.length - 1
      end

      def nest(parent, view)
        id = view.owner
        raise ArgumentError, "duplicate viewport" if @nested.key?(id)

        (@children[parent.owner] ||= {})[id] = true
        @nested[id] = view
        @pending.delete(id)
      end

      # Pause the entire branch before a parent computes its next visible rows.
      # Awaiting frames keep only one generation alive and cannot dispatch.
      def suspend(view)
        @children[view.owner]&.each_key do |id|
          child = @nested.delete(id)
          next unless child

          child.route.focus = child.focus_after(nil)
          @pending[id] = child
          suspend(child)
        end
      end

      def refresh
        @roots.each { |view| suspend(view) }
        @roots.clear
      end

      def previous(id) = @pending[id]

      def retained(owner)
        view = if owner >= FIRST_LIST_BUTTON
                 @nested[owner] || @pending[owner]
               else
                 @roots.find { |root| root.owner == owner }
               end
        view if view && !empty_list?(view)
      end

      def finish_roots
        owners = @roots.to_h { |view| [view.owner, !empty_list?(view)] }
        @children.keys.each do |owner|
          prune(owner) if owner < FIRST_LIST_BUTTON && !owners[owner]
        end
        @pending.each_value { |view| yield view }
      end

      def commit(view)
        prune(view.owner)
      end

      def empty_list?(view)
        view.node.is_a?(VirtualList) && view.node.count.zero?
      end

      private

      def prune(owner)
        children = @children[owner]
        return unless children

        children.delete_if do |id, _|
          old = @pending.delete(id)
          next false unless old

          prune(id)
          @retire.call(old)
          true
        end
        @children.delete(owner) if children.empty?
      end
    end
    private_constant :Viewports

    private

    def retired_viewport?(id)
      Integer === id && id >= FIRST_LIST_BUTTON && id < (@next_list_button || FIRST_LIST_BUTTON) && !@lists[id]
    end

    def retire_nested(view)
      @image_stores.retire(view)
      return unless view.node.is_a?(VirtualList)

      if view.node.row_height
        mount = @uniform_mounts&.delete(view.owner)
        view.route.command = mount.handle.send(:unmount, mount) if mount
      elsif (state = view.node.settings.state)
        if @bound_lists&.fetch(state, nil) == view.owner
          @bound_lists.delete(state)
          state.send(:detach)
        end
      end
    end

    def nested_viewport(node, key, state)
      context = @lazy_visuals
      # Only a measured child owns a commit/retire cycle. A transient paint layer does not.
      raise ArgumentError, "a live paint layer cannot own a viewport" unless context.viewports

      parent = context.view
      ancestor = parent
      depth = 0
      while ancestor
        # A new closure on each recursive call defeats object identity checks.
        depth += 1
        if depth > 128 || (ancestor.node.respond_to?(:render) && ancestor.node.render.equal?(node.render))
          raise ArgumentError, "recursive lazy viewport"
        end

        ancestor = ancestor.parent
      end

      handle = node.settings.track_scroll if node.is_a?(VirtualList) && node.row_height && node.settings
      route = parent.visual(context.row, :viewport, [key, state, handle], 0) do |old|
        old || NestedRoute.new(next_list_token, {})
      end
      owner = route.id
      previous = @lists.previous(owner)
      view = ListFrame.new(node, owner, route.focus, key.count > 1, @lists, parent, route)
      @lists.nest(parent, view)
      @lists.commit(view) if @lists.empty_list?(view)
      @image_stores.nested(view, previous)
      owner
    end
  end
end
