# frozen_string_literal: true

module GPUI
  class State
    attr_reader :version

    def initialize(value)
      @value = snapshot(value)
      @type = [TrueClass, FalseClass].include?(value.class) ? [true, false] : value.class
      @version = 0
      @listeners = {}
    end

    def value
      dependencies = Thread.current[:gpui_dependencies]
      # A later read must not hide a change that happened during evaluation.
      dependencies[self] ||= @version if dependencies
      @value
    end

    def value=(next_value)
      if Thread.current.thread_variable_get(:gpui_worker)
        raise ThreadError, "update state in on_success, not in a background job"
      end
      valid = @type.is_a?(Array) ? @type.include?(next_value) : @type === next_value
      raise TypeError, "expected #{@type}" unless valid
      raise "computed blocks cannot write state" if Thread.current[:gpui_dependencies]

      @value = snapshot(next_value)
      @version += 1
      pending = Thread.current[:gpui_pending]
      pending ? pending[self] = method(:publish) : publish
      next_value
    end

    def subscribe(&listener)
      raise ArgumentError, "listener required" unless listener

      key = Object.new
      @listeners[key] = listener
      -> { @listeners.delete(key) }
    end

    private

    def snapshot(value, seen = {}.compare_by_identity)
      return seen[value] if seen.key?(value)

      case value
      when Array
        copy = seen[value] = value.dup
        copy.map! { |item| snapshot(item, seen) }.freeze
      when Hash
        copy = seen[value] = value.dup.clear
        value.each { |k, v| copy[snapshot(k, seen)] = snapshot(v, seen) }
        copy.freeze
      when String then value.dup.freeze
      else value
      end
    end

    def publish
      @listeners.values.each { |listener| listener.call(@value) }
    end
  end

  class Computed
    def initialize(&block)
      raise ArgumentError, "computed requires a block" unless block

      @block = block
    end

    def value
      raise "cyclic computation" if @evaluating

      evaluate unless @dependencies && @dependencies.all? { |state, version| state.version == version }
      # Flatten nested reads so cached computations have no permanent subscriptions.
      Thread.current[:gpui_dependencies]&.merge!(@dependencies) { |_, first, nested| [first, nested].min }
      @value
    end

    private

    def evaluate
      @evaluating = true
      parent = Thread.current[:gpui_dependencies]
      dependencies = Thread.current[:gpui_dependencies] = {}
      @value = @block.call
      @dependencies = dependencies
    ensure
      Thread.current[:gpui_dependencies] = parent
      @evaluating = false
    end
  end

  def self.computed(&block)
    Computed.new(&block)
  end

  def self.batch
    return yield if Thread.current[:gpui_pending]

    pending = Thread.current[:gpui_pending] = {}
    begin
      yield
    ensure
      Thread.current[:gpui_pending] = nil
      pending.each_value(&:call)
    end
  end

  class Component
    def memoized_children(button_style)
      unless @gpui_cache && @gpui_style == button_style
        @gpui_style = button_style
        @gpui_cache = GPUI.computed do
          builder = Builder.new(button_style)
          render(builder)
          builder.children.freeze
        end
      end
      @gpui_cache.value
    end

    def render(_ui)
      raise NotImplementedError, "implement render(ui)"
    end
  end

  class Builder
    def memoized(instance)
      raise TypeError, "expected GPUI::Component" unless instance.is_a?(Component)

      @children.concat(instance.memoized_children(@button_style))
      instance
    end

    def component(instance)
      raise TypeError, "expected GPUI::Component" unless instance.is_a?(Component)

      instance.render(self)
      instance
    end
  end
end
