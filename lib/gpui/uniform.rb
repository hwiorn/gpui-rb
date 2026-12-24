# frozen_string_literal: true

module GPUI
  # Native positions are relative to the visible viewport. Indexes are always
  # in data order, even when the first visible row is at the bottom.
  UniformListSnapshot = Data.define(:first, :limit, :count, :width, :height, :row_height, :offset_x, :offset_y,
                                    :content_width, :content_height, :y_flipped, :scrollable, :scrolled_to_end) do
    def logical_scroll_top_index
      y_flipped ? limit - 1 : first
    end

    def row_y(index)
      raise IndexError, "row outside visible range" unless index.is_a?(Integer) && index >= first && index < limit

      (y_flipped ? count - index - 1 : index) * row_height + offset_y
    end
  end

  class UniformListDecoration
    # Passive overlays use the same small layout subset as tooltips.
    class Overlay
      def initialize(&content)
        raise ArgumentError, "an overlay needs a content block" unless content

        @content = content
        freeze
      end

      def compute(viewport)
        raise TypeError, "expected a measured uniform viewport" unless viewport.is_a?(UniformListSnapshot)

        child = Builder.layout(:column, 0, Style.new, Style.new) { |ui| @content.call(ui, viewport) }
        validate(child, 1, { nodes: 128, shapes: 2048 })
        child
      end

      private

      def validate(node, depth, remaining)
        remaining[:nodes] -= 1
        raise ArgumentError, "uniform overlay too large" if depth > 8 || remaining[:nodes].negative?

        case node
        when Layout
          unless %i[row column].include?(node.kind) && !node.children.empty?
            raise ArgumentError, "expected a nonempty overlay row or column"
          end
          node.children.each { |child| validate(child, depth + 1, remaining) }
        when Text
          raise ArgumentError, "overlay text cannot have an ID" if node.id
        when Canvas
          remaining[:shapes] -= node.shapes.size
          raise ArgumentError, "too many decoration shapes" if remaining[:shapes].negative?
        else
          raise ArgumentError, "uniform overlay supports only rows, columns, text and canvas"
        end
      end
    end

    def self.overlay(&content) = Overlay.new(&content)

    # Controls use the same frame-local action and focus tables as lazy rows.
    class Interactive
      def initialize(&content)
        raise ArgumentError, "an interactive decoration needs a content block" unless content

        @content = content
        freeze
      end

      def compute(viewport)
        raise TypeError, "expected a measured uniform viewport" unless viewport.is_a?(UniformListSnapshot)

        child = Builder.layout(:column, 0, Style.new, Style.new) { |ui| @content.call(ui, viewport) }
        raise ArgumentError, "empty interactive decoration" if child.children.empty?

        child
      end
    end

    def self.interactive(&content) = Interactive.new(&content)

    def initialize(&draw)
      raise ArgumentError, "a decoration needs a drawing block" unless draw

      @draw = draw
      freeze
    end

    def compute(viewport)
      raise TypeError, "expected a measured uniform viewport" unless viewport.is_a?(UniformListSnapshot)

      drawing = Drawing.new(viewport.width, viewport.height)
      @draw.call(drawing, viewport)
      canvas = drawing.finish
      raise ArgumentError, "too many decoration shapes" if canvas.shapes.size > 2048

      canvas
    end
  end

  class UniformListScrollHandle
    def initialize
      @revision = GPUI.state(0)
      @observed = GPUI.state(0)
    end

    def scroll_to_item(index, strategy: :nearest, offset: 0, strict: false)
      unless index.is_a?(Integer) && index.between?(0, (@count || 10_000_000) - 1)
        raise IndexError, "scroll target outside uniform list"
      end
      raise ArgumentError, "unknown scroll strategy" unless %i[top center bottom nearest].include?(strategy)
      raise ArgumentError, "expected an offset of 0..511 rows" unless offset.is_a?(Integer) && offset.between?(0, 511)
      raise TypeError, "expected boolean strict" unless strict.equal?(true) || strict.equal?(false)

      request(kind: :item, index:, strategy:, offset:, strict:)
    end

    def scroll_to_bottom
      request(kind: :bottom)
    end

    def snapshot
      @observed.value
      @snapshot
    end

    def logical_scroll_top_index
      @revision.value
      observed = snapshot
      return 0 if @count == 0

      return @pending.fetch(:index, @bottom_index) if @pending

      observed&.logical_scroll_top_index
    end

    def y_flipped? = snapshot&.y_flipped
    def scrollable? = snapshot&.scrollable
    def scrolled_to_end? = snapshot&.scrolled_to_end

    private

    def request(**command)
      @revision.value += 1
      @pending = command.merge(revision: @revision.value).freeze
      nil
    end

    def mount(binding, count, y_flipped, deferred = nil)
      if @binding && !@binding.equal?(binding)
        raise ArgumentError, "uniform scroll handle already mounted"
      end
      @pending ||= deferred if deferred && deferred[:revision] == @revision.value
      if @pending && @pending[:index] && @pending[:index] >= count
        raise IndexError, "scroll target outside uniform list"
      end

      @binding = binding
      @count = count
      # GPUI uses usize::MAX for bottom. Expose a real data index instead.
      @bottom_index = y_flipped ? 0 : count - 1
      @revision.value
      @pending
    end

    def unmount(binding)
      return unless @binding.equal?(binding)

      command = @pending
      @binding = @pending = @count = @bottom_index = nil
      publish(nil, nil)
      command
    end

    def publish(snapshot, revision)
      acknowledged = @pending && @pending[:revision] == revision
      @pending = nil if acknowledged
      return if @snapshot == snapshot && !acknowledged

      @snapshot = snapshot
      @observed.value += 1
    end
  end

  UniformSettings = Data.define(:track_scroll, :decoration, :sizing, :horizontal_sizing, :width_from_item, :y_flipped)
  private_constant :UniformSettings

  class Builder
    def uniform_list(count:, height: 320, width: nil, row_height: 24, scroll_to: nil, scroll_revision: 0,
                     focus_key: nil, item_key: nil, track_scroll: nil, decoration: nil, sizing: :auto,
                     horizontal_sizing: :fit_list, width_from_item: nil, y_flipped: false, &render)
      unless row_height == :auto || (row_height.is_a?(Integer) && row_height.between?(1, 65_535))
        raise ArgumentError, "expected row_height :auto or 1..65535"
      end
      raise ArgumentError, "expected :auto or :infer" unless %i[auto infer].include?(sizing)
      if height == :auto
        sizing = :infer
        height = row_height == :auto ? 4096 : [4096, 512 * row_height].min
      end
      unless %i[fit_list unconstrained].include?(horizontal_sizing)
        raise ArgumentError, "expected :fit_list or :unconstrained"
      end
      unless width_from_item.nil? || (count.is_a?(Integer) && width_from_item.is_a?(Integer) &&
                                     width_from_item.between?(0, count - 1))
        raise IndexError, "width sample outside uniform list"
      end
      raise TypeError, "expected boolean y_flipped" unless y_flipped.equal?(true) || y_flipped.equal?(false)
      unless track_scroll.nil? || track_scroll.is_a?(UniformListScrollHandle)
        raise TypeError, "expected a UniformListScrollHandle"
      end
      unless decoration.nil?
        layers = decoration.is_a?(Array) ? decoration.dup : [decoration]
        raise ArgumentError, "expected at least one decoration" if layers.empty?

        layers.each do |layer|
          unless layer.is_a?(UniformListDecoration) || layer.is_a?(UniformListDecoration::Overlay) ||
                 layer.is_a?(UniformListDecoration::Interactive)
            raise TypeError, "expected a UniformListDecoration"
          end
        end
        decoration = layers.freeze
      end
      if track_scroll && (!scroll_to.nil? || scroll_revision != 0)
        raise ArgumentError, "choose track_scroll or scroll_to"
      end

      settings = if track_scroll || decoration || width_from_item || y_flipped ||
                    sizing != :auto || horizontal_sizing != :fit_list
                   UniformSettings.new(track_scroll, decoration, sizing, horizontal_sizing, width_from_item, y_flipped)
                 end
      append_list(count, height, width, row_height, :top, scroll_to, scroll_revision, nil, render, focus_key, item_key,
                  settings:)
    end
  end

  class Session
    UniformMount = Struct.new(:handle, :id, :generation)
    private_constant :UniformMount

    def uniform_snapshot(id, generation, owner, revision, json)
      mount = current_uniform(id, generation, owner)
      return false unless mount

      observed = uniform_measurement(@lists.fetch(id).node, json)
      mount.handle.send(:publish, observed, revision)
      @dirty
    end

    def uniform_decoration(id, generation, owner, json)
      return unless current_uniform(id, generation, owner)

      frame = @lists.fetch(id)
      layers = frame.node.settings.decoration
      return unless layers

      view = uniform_measurement(frame.node, json)
      # Unlike a deferred observation this runs synchronously inside prepaint.
      # Track reactive reads, but expose neither window actions nor state writes.
      payload = track_reads(frame.dependencies) do
        children = layers.map.with_index do |decoration, index|
          child = decoration.compute(view)
          if decoration.is_a?(UniformListDecoration::Interactive)
            key = [:uniform_decoration, index]
            { live: encode_list_item(child, frame, [key, view], visual_row: key) }
          else
            encode(child)
          end
        end
        JSON.generate(children.one? ? children.first : children)
      end
      raise ArgumentError, "uniform overlay exceeds 1 MiB" if payload.bytesize > 1_048_576

      @image_stores.publish(frame)
      subscribe if @active
      payload
    rescue Exception # A failed prepaint must not publish actions under the previous frame's tokens.
      frame&.reset
      @image_stores.publish(frame) if frame
      raise
    end

    private

    def uniform_measurement(node, json)
      view = UniformListSnapshot.new(**JSON.parse(json, symbolize_names: true))
      unless view.first.is_a?(Integer) && view.limit.is_a?(Integer) && view.first >= 0 &&
             view.limit.between?(view.first + 1, node.count) && view.limit - view.first <= 1024 &&
             view.count.eql?(node.count) && (node.row_height == :auto || view.row_height == node.row_height)
        raise ArgumentError, "invalid uniform list range"
      end
      coordinates = [view.width, view.height, view.row_height, view.content_width, view.content_height,
                     view.offset_x, view.offset_y]
      unless coordinates.all? { |n| (Integer === n || Float === n) && n.finite? } &&
             view.row_height.positive? &&
             view.width.positive? && view.width <= 16_777_216 && view.height.positive? && view.height <= 4096 &&
             view.content_width.positive? && view.content_height.positive?
        raise ArgumentError, "invalid uniform list bounds"
      end
      unless view.y_flipped == node.settings.y_flipped && [true, false].include?(view.scrollable) &&
             [true, false, nil].include?(view.scrolled_to_end)
        raise ArgumentError, "invalid uniform list flags"
      end
      view
    end

    def current_uniform(id, generation, owner)
      return if @desktop.closed? || generation != @table_generation

      return if retired_viewport?(id)

      mount = @uniform_mounts&.fetch(owner, nil)
      mount if mount && mount.generation == generation && mount.id == id
    end

    def encode_uniform(node, id)
      options = node.settings
      wire = options.to_h.except(:track_scroll, :decoration).compact
      return wire unless options.track_scroll || options.decoration

      owner = if options.track_scroll && id < FIRST_LIST_BUTTON
                @focus_slots.register(:uniform_scroll, options.track_scroll)
              else
                @lists[id].owner
              end
      @uniform_mounts ||= {}
      mount = @uniform_mounts[owner] ||= UniformMount.new(options.track_scroll || UniformListScrollHandle.new)
      mount.id = id
      mount.generation = @table_generation
      # The parent may supply successive records in separate GPUI batches.
      route = @lists[id].route
      command = mount.handle.send(:mount, mount, node.count, options.y_flipped, route&.command)
      route.command = nil if route
      wire[:owner] = owner
      wire[:command] = command if command
      wire[:decoration] = true if options.decoration
      wire
    end

    def retire_uniforms(current = nil)
      @uniform_mounts&.delete_if do |_, mount|
        next false if current && mount.id >= FIRST_LIST_BUTTON

        if mount.generation == current
          mount.handle.send(:publish, nil, nil) if @lists[mount.id].node.count.zero?
          false
        else
          mount.handle.send(:unmount, mount)
          true
        end
      end
    end
  end

  def self.dispatch_uniform_snapshot(route, id, generation, owner, revision, json)
    @windows.fetch(route).uniform_snapshot(id, generation, owner, revision, json)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_uniform_snapshot

  def self.dispatch_uniform_decoration(route, id, generation, owner, json)
    @windows.fetch(route).uniform_decoration(id, generation, owner, json)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_uniform_decoration
end
