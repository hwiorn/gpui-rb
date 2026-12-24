# frozen_string_literal: true

module GPUI
  ScrollArea = Data.define(:layout, :handle, :restrict_scroll_to_axis, :on_scroll)
  ScrollMarker = Data.define(:anchor, :children)

  ScrollSnapshot = Data.define(:offset, :max_offset, :bounds, :logical_scroll_top, :logical_scroll_bottom, :items) do
    def top_item = logical_scroll_top.first
    def bottom_item = logical_scroll_bottom.first
    def children_count = items.size

    def bounds_for_item(index)
      raise TypeError, "expected Integer index" unless index.is_a?(Integer)

      items[index] if index.between?(0, items.length - 1)
    end

    class << self
      private

      def decode(json, count)
        data = JSON.parse(json)
        raise ArgumentError, "invalid scroll report" unless data.is_a?(Hash)

        items = data["items"]
        raise ArgumentError, "unexpected scroll item count" unless items.is_a?(Array) && items.size == count

        new(vector(data["offset"], 2), vector(data["max_offset"], 2, 0), vector(data["bounds"], 4, 2),
            logical(data["logical_scroll_top"], count), logical(data["logical_scroll_bottom"], count),
            items.map { |rect| vector(rect, 4, 2) }.freeze)
      rescue JSON::ParserError => error
        raise ArgumentError, "invalid scroll report: #{error.message}"
      end

      def vector(values, size, positive_from = size)
        unless values.is_a?(Array) && values.size == size && values.all? { |n| n.is_a?(Numeric) && n.finite? } &&
               values.drop(positive_from).none?(&:negative?)
          raise ArgumentError, "invalid scroll coordinates"
        end
        values.freeze
      end

      def logical(pair, count)
        index, = vector(pair, 2)
        unless index.is_a?(Integer) && index.between?(0, [count - 1, 0].max)
          raise ArgumentError, "invalid scroll item"
        end
        pair
      end
    end
  end

  class ScrollHandle
    def initialize
      @request = GPUI.state({})
      @observed = GPUI.state([])
      @acknowledged = 0
    end

    def anchor = ScrollAnchor.for_handle(self)
    def snapshot = @observed.value.first
    def offset = snapshot&.offset
    def max_offset = snapshot&.max_offset
    def bounds = snapshot&.bounds
    def top_item = snapshot&.top_item
    def bottom_item = snapshot&.bottom_item
    def logical_scroll_top = snapshot&.logical_scroll_top
    def logical_scroll_bottom = snapshot&.logical_scroll_bottom
    def children_count = snapshot&.children_count

    def bounds_for_item(index)
      raise TypeError, "expected Integer index" unless index.is_a?(Integer)

      snapshot&.bounds_for_item(index)
    end

    def set_offset(x:, y:)
      [x, y].each do |coordinate|
        raise TypeError, "expected Integer or Float offset" unless coordinate.is_a?(Integer) || coordinate.is_a?(Float)
        raise ArgumentError, "offset outside pixel range" unless coordinate.abs <= 16_777_216
      end
      request(op: :offset, x:, y:)
    end

    def scroll_to_bottom = request(op: :bottom)
    def scroll_to_item(index) = item(:item, index)
    def scroll_to_top_of_item(index) = item(:top, index)

    private

    def initialize_copy(_original)
      raise TypeError, "scroll handles cannot be copied; create a new handle"
    end

    def item(op, index)
      raise TypeError, "expected Integer index" unless index.is_a?(Integer)
      raise IndexError, "invalid scroll index" unless index.between?(0, 65_534)

      request(op:, index:)
    end

    def request(**command)
      @request.value = command
      nil
    end

    # The command state participates in normal GPUI dependency tracking. A
    # second identical request is still a new native instruction.
    def pending
      command = @request.value
      [@request.version, @request.version > @acknowledged ? command : nil]
    end

    def check_owner(owner)
      raise ArgumentError, "scroll handle is mounted in another window" if @owner && !@owner.equal?(owner)
    end

    def attach(owner)
      check_owner(owner)
      @owner = owner
    end

    def detach(owner, expired: nil)
      return unless @owner.equal?(owner)

      @owner = nil
      @acknowledged = expired if expired && expired > @acknowledged
      @observed.value = [] unless @observed.value.empty?
    end

    def receive(revision, observation)
      return false unless @request.version == revision

      @acknowledged = revision
      return false if snapshot == observation

      @observed.value = [observation]
      true
    end
  end

  class ScrollAnchor
    attr_reader :handle

    def self.for_handle(handle)
      raise TypeError, "expected ScrollHandle" unless handle.is_a?(ScrollHandle)

      new(handle)
    end

    def initialize(handle)
      @handle = handle
      freeze
    end
    private_class_method :new

    def scroll_to
      handle.__send__(:request, op: :anchor, target: self)
    end
  end

  class Builder
    def scroll_anchor(anchor, &block)
      raise TypeError, "expected ScrollAnchor" unless anchor.is_a?(ScrollAnchor)

      children = Builder.layout(:column, 0, @button_style, Style.new, &block).children
      raise ArgumentError, "scroll anchor requires content" if children.empty?

      append(ScrollMarker.new(anchor, children))
    end
  end

  class Session
    class ScrollRegistry
      Mount = Data.define(:owner, :handle, :kind, :count, :callback, :revision, :anchors, :slot)

      def initialize(viewports)
        @viewports = viewports
        @lazy = {}
        @identity = Object.new
        @next_owner = 0
        @mounted = {}
        @by_owner = {}
      end

      def reset
        @pending = {}
      end

      def render(layout, area, view = nil, slot = nil)
        previous = @scope
        @scope = nil
        return { children: yield } unless area&.handle

        handle = area.handle
        target = view ? view.scrolls : @pending
        if target.key?(handle) || (view && @pending.key?(handle))
          raise ArgumentError, "duplicate scroll handle in window"
        end

        handle.__send__(:check_owner, @identity)
        old = if view
                @lazy.dig(view.owner, handle)
              else
                @root&.fetch(handle, nil)
              end
        count = layout.children.length
        # GPUI keeps the old child bounds when an empty container skips
        # measurement. Retire its native state on this boundary or axis change.
        owner = if old && old.slot == slot && old.kind == layout.kind && old.count.zero? == count.zero?
                  old.owner
                else
                  @next_owner += 1
                end
        revision, command = handle.__send__(:pending)
        @scope = target[handle] = Mount.new(owner, handle, layout.kind, count, area.on_scroll, revision, {}, slot)
        children = yield
        tracking = { owner:, revision: }
        tracking[:command] = validate(command) if command
        { children:, tracking: }
      ensure
        @scope = previous
      end

      def marker(anchor)
        unless @scope && @scope.handle.equal?(anchor.handle)
          raise ArgumentError, "anchor must belong to the enclosing tracked scroll"
        end
        anchors = @scope.anchors
        raise ArgumentError, "duplicate scroll anchor" if anchors.key?(anchor)

        { owner: @scope.owner, id: (anchors[anchor] = anchors.size) }
      end

      def start
        @mounted.each_key { |handle| handle.__send__(:check_owner, @identity) }
        @mounted.each_key { |handle| handle.__send__(:attach, @identity) }
        @active = true
      end

      def finish
        @root = @pending
        reconcile
      end

      # Commit only serialized batches. A parent repaint can suspend a nested
      # route; keep its handle attached but never call last draw's handler.
      def publish(view)
        return if @lazy.empty? && view.scrolls.empty?

        if view.scrolls.empty?
          @lazy.delete(view.owner)
        else
          @lazy[view.owner] = view.scrolls.dup
        end
        reconcile
      end

      private def reconcile
        next_mounts = @root.dup
        listeners = @root.values
        @lazy.delete_if do |owner, mounts|
          view = @viewports.retained(owner)
          next true unless view

          mounts.each do |handle, mount|
            raise ArgumentError, "duplicate scroll handle in window" if next_mounts.key?(handle)

            next_mounts[handle] = mount
            listeners << mount if view.scrolls[handle].equal?(mount) && !@viewports.previous(owner)
          end
          false
        end
        if @active
          @mounted.each do |handle, old|
            next if next_mounts[handle]&.owner == old.owner

            handle.__send__(:detach, @identity, expired: old.slot && !next_mounts.key?(handle) ? old.revision : nil)
          end
          next_mounts.each_key { |handle| handle.__send__(:attach, @identity) }
        end
        @mounted = next_mounts
        @by_owner = listeners.to_h { |mount| [mount.owner, mount] }
      end

      def close
        @mounted.each_key { |handle| handle.__send__(:detach, @identity) } if @active
        @active = false
        @mounted.clear
        @lazy.clear
        @root = @pending = nil
        @by_owner.clear
      end

      def fetch(owner, revision)
        mount = @by_owner[owner]
        mount if @active && mount && mount.revision == revision
      end

      private

      def validate(command)
        case command.fetch(:op)
        when :anchor
          id = @scope.anchors.fetch(command.fetch(:target)) { raise ArgumentError, "scroll anchor is not mounted" }
          return { op: :anchor, id: }
        when :offset
          if (@scope.kind == :scroll && !command[:x].zero?) || (@scope.kind == :scroll_x && !command[:y].zero?)
            raise ArgumentError, "scroll offset outside active axis"
          end
        when :top, :item
          raise IndexError, "scroll index outside child range" unless command[:index] < @scope.count
        end
        if @scope.kind == :scroll_x && %i[top bottom].include?(command[:op])
          raise ArgumentError, "vertical command on a horizontal scroll"
        end
        command
      end
    end
    private_constant :ScrollRegistry

    def scroll_snapshot(owner, revision, json)
      mount = @scrolls.fetch(owner, revision)
      return unless mount

      observation = ScrollSnapshot.__send__(:decode, json, mount.count)
      return unless mount.handle.__send__(:receive, revision, observation)

      in_window { mount.callback.call(observation) } if mount.callback
      interaction_update if @dirty || mount.callback
    end

    private def encode_scroll(layout, area = nil)
      if @lazy_visuals && !@lazy_visuals.viewports
        raise ArgumentError, "a live paint layer cannot own a scroll"
      end

      id = @lazy_visuals ? lazy_visual_id(:scroll, [layout.kind, area&.handle]) : (@scroll_id += 1)
      data = { style: layout.style.pixels, kind: :scroll, gap: layout.gap, id: }
      data[:axis] = :horizontal if layout.kind == :scroll_x
      data[:axis] = :both if layout.kind == :scroll_both
      data[:restrict_scroll_to_axis] = true if area&.restrict_scroll_to_axis
      content = @scrolls.render(layout, area, @lazy_visuals&.view, @lazy_visuals && id) do
        layout.children.map { |child| block_given? ? yield(child) : encode(child) }
      end
      data.merge(content)
    end

    private def encode_scroll_marker(node)
      tracking = @scrolls.marker(node.anchor)
      children = node.children.map { |child| block_given? ? yield(child) : encode(child) }
      tracking.merge(kind: :scroll_anchor, children:)
    end
  end

  def self.dispatch_scroll_snapshot(route, owner, revision, json)
    @windows.fetch(route).scroll_snapshot(owner, revision, json)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_scroll_snapshot
end
