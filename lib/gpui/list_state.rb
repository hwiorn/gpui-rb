# frozen_string_literal: true

module GPUI
  ListBounds = Data.define(:x, :y, :width, :height)
  ListPoint = Data.define(:x, :y)
  ListOffset = Data.define(:item_ix, :offset_in_item)
  ListScrollEvent = Data.define(:visible_range, :count, :is_scrolled, :is_following_tail)
  ListSettings = Data.define(:state, :sizing)

  # An opaque, list-owned identity. Never expose the lifetime of a Rust handle.
  class ListFocusHandle
    def initialize(state, token)
      @state = state
      @token = token
      freeze
    end
    private_class_method :new

    def index = @state.send(:focus_index, @token)
    def focused? = @state.send(:focus_status, @token)

    def focus
      @state.send(:focus_row, @token)
      self
    end

    private

    def token_for(state)
      raise ArgumentError, "focus handle belongs to another list" unless @state.equal?(state)

      @token
    end
  end

  # The desired row count is synchronous. All geometric observations are from
  # the last native layout, never inferred from configured sizes or row hints.
  class ListState
    MAX_COUNT = 100_000
    MAX_PENDING = 1_024
    private_constant :MAX_COUNT, :MAX_PENDING

    attr_reader :alignment, :overdraw

    def initialize(count:, alignment: :top, overdraw: 96)
      raise ArgumentError, "expected :top or :bottom" unless %i[top bottom].include?(alignment)
      unless overdraw.is_a?(Integer) && overdraw.between?(0, 2_048)
        raise ArgumentError, "expected overdraw in 0..2048"
      end

      @alignment = alignment
      @overdraw = overdraw
      @count = @base_count = check_count(count)
      @revision = GPUI.state(0)
      @observation = GPUI.state(0)
      @commands = []
      @ack = 0
      @initial = { measure_all: false, follow: :normal, hint: nil }
      @watched = {}
      @focus_sequence = 0
      @focus_rows = @base_focus = {}
    end

    def item_count
      @revision.value
      @count
    end

    def measure_all
      enqueue(:measure_all)
    end

    def with_uniform_item_height(height)
      enqueue(:with_uniform_item_height, height: pixels(height, 1))
    end

    def reset(count)
      resize(:reset, count)
    end

    def reset_with_uniform_height(count, height)
      resize(:reset_with_uniform_height, count, height: pixels(height, 1))
    end

    def remeasure
      enqueue(:remeasure)
    end

    def remeasure_items(range)
      first, limit = checked_range(range)
      enqueue(:remeasure_items, first:, limit:)
    end

    def splice(range, count)
      first, limit = checked_range(range)
      check_count(count)
      resize(:splice, @count - (limit - first) + count, first:, limit:, insert: count)
    end

    def focus_handle
      @focus_sequence += 1
      ListFocusHandle.send(:new, self, @focus_sequence)
    end

    # True creates an anonymous native handle. A named handle can move to
    # another replacement row and explicitly request or inspect focus.
    def splice_focusable(range, focusable)
      first, limit = checked_range(range)
      raise ArgumentError, "expected an array of focus handles or booleans" unless focusable.is_a?(Array)

      count = check_count(@count - (limit - first) + focusable.size)
      flags = focusable.map do |handle|
        case handle
        when true, false then handle
        when ListFocusHandle then handle.send(:token_for, self)
        else raise ArgumentError, "expected a list focus handle or boolean"
        end
      end
      resize(:splice_focusable, count, first:, limit:, focusable: flags.freeze)
    end

    def scroll_by(distance)
      enqueue(:scroll_by, distance: pixels(distance))
    end

    def scroll_to(index, offset: 0)
      enqueue(:scroll_to, index: check_index(index), offset: pixels(offset, 0))
    end

    def scroll_to_reveal_item(index)
      enqueue(:scroll_to_reveal_item, index: check_index(index))
    end

    def scroll_to_end
      enqueue(:scroll_to_end)
    end

    def set_follow_mode(mode)
      raise ArgumentError, "expected :normal or :tail" unless %i[normal tail].include?(mode)

      enqueue(:set_follow_mode, mode:)
    end

    def pause_following_tail
      enqueue(:pause_following_tail)
    end

    def scrollbar_drag_started
      enqueue(:scrollbar_drag_started)
    end

    def scrollbar_drag_ended
      enqueue(:scrollbar_drag_ended)
    end

    def set_offset_from_scrollbar(x, y)
      enqueue(:set_offset_from_scrollbar, x: pixels(x), y: pixels(y))
    end

    def set_scroll_handler(&handler)
      touch
      @scroll_handler = handler
      self
    end

    def set_item_measurement_readiness(&predicate)
      touch
      @readiness = predicate
      self
    end

    def measured?
      !report.nil?
    end

    def measured_item_count = report&.fetch("count")
    def logical_scroll_top = report&.fetch("top")
    def viewport_bounds = report&.fetch("viewport")
    def max_offset_for_scrollbar = report&.fetch("max")
    def scroll_px_offset_for_scrollbar = report&.fetch("offset")
    def is_scrolled_to_end = report&.fetch("at_end")
    def is_following_tail = report&.fetch("following")
    def is_scrollbar_dragging = report&.fetch("dragging")
    def bounds_for_item(index) = item_report(index)&.at(0)
    def item_is_above_viewport(index) = item_report(index)&.at(1)
    def item_is_below_viewport(index) = item_report(index)&.at(2)

    def observe_items(*queries)
      update_observations(queries, true)
    end

    def unobserve_items(*queries)
      update_observations(queries, false)
    end

    def clear_observations
      touch unless @watched.empty?
      @watched.clear
      self
    end

    def observed_items
      @revision.value
      @watched.keys.freeze
    end

    private

    def check_count(count)
      raise ArgumentError, "expected 0..#{MAX_COUNT} items" unless count.is_a?(Integer) && count.between?(0, MAX_COUNT)

      count
    end

    def check_index(index)
      raise IndexError, "item outside list" unless index.is_a?(Integer) && index.between?(0, @count - 1)

      index
    end

    def checked_range(range)
      unless range.is_a?(Range) && range.begin.is_a?(Integer) && range.end.is_a?(Integer)
        raise TypeError, "expected a bounded integer range"
      end
      limit = range.end + (range.exclude_end? ? 0 : 1)
      raise IndexError, "range outside list" unless range.begin >= 0 && limit.between?(range.begin, @count)

      [range.begin, limit]
    end

    def pixels(value, minimum = -16_777_216)
      unless (value.is_a?(Float) || value.is_a?(Integer)) && value.finite? && value.between?(minimum, 16_777_216)
        raise ArgumentError, "pixel value out of range"
      end

      value
    end

    def touch
      @revision.value += 1
    end

    def enqueue(kind, **arguments)
      raise RangeError, "too many pending list commands" if @commands.size >= MAX_PENDING

      touch
      @commands << arguments.merge(kind:).freeze
      self
    end

    def resize(kind, count, **arguments)
      check_count(count)
      focus_rows = shifted_focus(@focus_rows, kind, arguments)
      enqueue(kind, count:, **arguments)
      @count = count
      @focus_rows = focus_rows
      @watched.delete_if { |index, _| index >= count }
      self
    end

    def shifted_focus(rows, kind, arguments)
      return {} if kind == :reset || kind == :reset_with_uniform_height
      return rows unless kind == :splice || kind == :splice_focusable

      first, limit = arguments.values_at(:first, :limit)
      flags = arguments[:focusable]
      delta = (flags ? flags.size : arguments.fetch(:insert)) - (limit - first)
      next_rows = {}
      rows.each do |index, handle|
        next_rows[index] = handle if index < first
        next_rows[index + delta] = handle if index >= limit
      end
      flags&.each_with_index { |flag, offset| next_rows[first + offset] = flag if flag }
      tokens = next_rows.values.grep(Integer)
      raise ArgumentError, "a focus handle may only occupy one row" unless tokens.uniq.size == tokens.size

      next_rows
    end

    def focus_index(token)
      @revision.value
      @focus_rows.key(token)
    end

    def focus_status(token)
      snapshot = report
      return unless snapshot && focus_index(token)

      snapshot["focused"] == token
    end

    def focus_row(token)
      index = focus_index(token)
      raise IndexError, "focus handle is not assigned to a row" unless index

      enqueue(:focus, index:, token:)
    end

    def update_observations(queries, enabled)
      spans = queries.map do |query|
        if query.is_a?(Range)
          first, limit = checked_range(query)
          first...limit
        else
          [check_index(query)]
        end
      end
      touch unless spans.empty?
      spans.each do |indices|
        indices.each { |index| enabled ? @watched[index] = true : @watched.delete(index) }
      end
      self
    end

    def report
      @observation.value
      @report
    end

    def item_report(index)
      check_index(index)
      unless @watched.key?(index)
        touch if @owner && !Thread.current[:gpui_dependencies]
        @watched[index] = true
      end
      report&.fetch("items")&.fetch(index, nil)
    end

    def mount(owner, generation, slot)
      if @owner && (!@owner.equal?(owner) || @generation == generation)
        raise ArgumentError, "a ListState may only be mounted once"
      end

      @revision.value
      @owner = owner
      @generation = generation
      { slot:, overdraw: @overdraw, base_count: @base_count, ack: @ack,
        commands: @commands.dup, observe: @watched.keys, initial_focus: @base_focus.to_a,
        readiness: !@readiness.nil?, **@initial }
    end

    def detach
      @owner = @report = @generation = nil
    end

    def accept(data)
      count = data.fetch("count")
      ack = data.delete("ack")
      unless ack.is_a?(Integer) && ack.between?(@ack, @ack + @commands.size)
        raise ArgumentError, "invalid list acknowledgement"
      end
      data["viewport"] = ListBounds.new(*data.fetch("viewport"))
      data["top"] = ListOffset.new(*data.fetch("top"))
      %w[max offset].each { |name| data[name] = ListPoint.new(*data.fetch(name)) }
      data["items"] = data.fetch("items").to_h do |index, bounds, above, below|
        [index, [bounds && ListBounds.new(*bounds), above, below].freeze]
      end.freeze

      @commands.shift(ack - @ack).each do |command|
        @base_focus = shifted_focus(@base_focus, command.fetch(:kind), command)
        case command[:kind]
        when :set_follow_mode then @initial[:follow] = command[:mode]
        when :measure_all then @initial[:measure_all] = true
        when :reset then @initial[:hint] = nil
        when :reset_with_uniform_height, :with_uniform_item_height then @initial[:hint] = command[:height]
        end
      end
      @ack = ack
      @base_count = count
      return false if data == @report

      @report = data.freeze
      @observation.value += 1
      true
    end

    attr_reader :scroll_handler, :readiness
  end

  class Session
    def list_measurement_checkpoint(id, generation)
      return unless generation == @table_generation && !@lists.empty? && !retired_viewport?(id)

      frame = checked_list(id, 0, 0)
      raise ArgumentError, "measurement requires a variable list" if frame.node.row_height

      frame.measurement_checkpoint
      @image_stores.publish(frame)
      @scrolls.publish(frame)
    end

    def list_report(id, generation, json)
      return false unless generation == @table_generation && !@lists.empty? && !retired_viewport?(id)

      frame = checked_list(id, 0, 0)
      state = frame.node.settings.state unless frame.node.row_height
      return false unless state

      data = JSON.parse(json)
      raise ArgumentError, "list count changed during measurement" unless data.fetch("count") == frame.node.count

      state.send(:accept, data) && @dirty == true
    end

    def list_item_ready(id, generation, index)
      return true unless generation == @table_generation && !@lists.empty? && !retired_viewport?(id)

      frame = checked_list(id, index, index + 1)
      predicate = frame.node.settings&.state&.send(:readiness)
      return true unless predicate

      ready = track_reads(frame.dependencies) { predicate.call(index) }
      raise TypeError, "measurement readiness must be boolean" unless ready.equal?(true) || ready.equal?(false)

      subscribe if @active
      ready
    end

    private

    def encode_list_state(node, id)
      state = node.settings.state
      @bound_lists ||= {}
      @list_owner ||= Object.new
      if id >= FIRST_LIST_BUTTON
        slot = id
        if @bound_lists.key?(state) && @bound_lists[state] != id
          raise ArgumentError, "a ListState may only be mounted once"
        end
        generation = Object.new
      else
        slot = @focus_slots.register(:list_state, state)
        generation = @table_generation
      end
      wire = state.send(:mount, @list_owner, generation, slot)
      @bound_lists[state] = id >= FIRST_LIST_BUTTON ? id : generation
      wire.merge(sizing: node.settings.sizing)
    end

    def retire_list_states(current = nil)
      @bound_lists&.delete_if do |state, generation|
        next false if current && (generation == current || generation >= FIRST_LIST_BUTTON)

        state.send(:detach)
        true
      end
    end
  end

  def self.dispatch_list_measurement_checkpoint(route, id, generation)
    @windows.fetch(route).list_measurement_checkpoint(id, generation)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_list_measurement_checkpoint

  def self.dispatch_list_report(route, id, generation, json)
    @windows.fetch(route).list_report(id, generation, json)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_list_report

  def self.dispatch_list_ready(route, id, generation, index)
    @windows.fetch(route).list_item_ready(id, generation, index)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_list_ready
end
