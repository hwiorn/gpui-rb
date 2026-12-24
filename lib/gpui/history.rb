# frozen_string_literal: true

module GPUI
  class History
    Frame = Data.define(:past, :current, :future, :saved, :revision)
    private_constant :Frame

    def initialize(initial, limit: 100)
      raise ArgumentError, "expected positive history limit" unless limit.is_a?(Integer) && limit.positive?

      @limit = limit
      @types = [true, false].include?(initial) ? [TrueClass, FalseClass] : [initial.class]
      first = snapshot(initial)
      @frame = State.new(Frame.new([].freeze, first, [].freeze, first, 0))
    end

    def value
      @frame.value.current
    end

    def revision
      @frame.value.revision
    end

    def dirty?
      !value.eql?(@frame.value.saved)
    end

    def save
      @frame.value = @frame.value.with(saved: value) if dirty?
      nil
    end

    def reset(next_value)
      current = snapshot(next_value)
      @frame.value = Frame.new([].freeze, current, [].freeze, current, revision + 1)
      nil
    end

    def commit(next_value, revision: nil)
      frame = @frame.value
      return false unless revision.nil? || frame.revision.eql?(revision)

      current = snapshot(next_value)
      return false if current.eql?(frame.current)

      replace((frame.past + [frame.current]).last(@limit), current, [])
    end

    def undo?
      !@frame.value.past.empty?
    end

    def redo?
      !@frame.value.future.empty?
    end

    def undo
      frame = @frame.value
      undo? && replace(frame.past[0...-1], frame.past.last, frame.future + [frame.current])
    end

    def redo
      frame = @frame.value
      redo? && replace(frame.past + [frame.current], frame.future.last, frame.future[0...-1])
    end

    private

    def replace(past, current, future)
      @frame.value = @frame.value.with(past: past.freeze, current:, future: future.freeze, revision: revision + 1)
      true
    end

    def snapshot(data)
      raise TypeError, "incompatible history value" unless @types.include?(data.class)

      validate(data)
      State.new(data).value
    end

    def validate(item, seen = {}.compare_by_identity)
      return if seen.key?(item)

      seen[item] = true
      case item
      when Array then item.each { |child| validate(child, seen) }
      when Hash
        raise TypeError, "unsupported hash default" if item.default_proc || !item.default.nil?

        item.each { |key, child| validate(key, seen); validate(child, seen) }
      when String, Symbol, Integer, Float, TrueClass, FalseClass, NilClass then nil
      else raise TypeError, "expected scalar, array or hash"
      end
    end
  end
end
