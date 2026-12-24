# frozen_string_literal: true

require "json"
require "socket"

module GPUI
  class Reload
    LIMIT = 4096

    def self.read(io)
      line = io.gets(LIMIT + 1)
      return unless line
      raise ArgumentError, "invalid reload message" unless line.end_with?("\n") && line.bytesize <= LIMIT

      values = JSON.parse(line, max_nesting: 2)
      unless values.is_a?(Hash) && values.values.all? { |value| scalar?(value) }
        raise ArgumentError, "invalid reload state"
      end
      values
    rescue JSON::ParserError
      raise ArgumentError, "invalid reload JSON"
    end

    def self.scalar?(value)
      [Integer, String, TrueClass, FalseClass].include?(value.class) ||
        (value.instance_of?(Float) && value.finite?)
    end

    def initialize(previous, io)
      @previous = previous
      @io = io
      @values = {}
    end

    def state(initial, key)
      unless (key.is_a?(Symbol) || key.is_a?(String)) && /\A[a-zA-Z_][a-zA-Z0-9_.-]{0,63}\z/.match?(key.to_s)
        raise ArgumentError, "expected a short reload key"
      end
      key = key.to_s.dup.freeze
      raise ArgumentError, "duplicate reload key" if @values.key?(key)

      previous = @previous[key]
      booleans = [TrueClass, FalseClass]
      compatible = initial.instance_of?(previous.class) ||
                   (booleans.include?(initial.class) && booleans.include?(previous.class))
      state = State.new(compatible ? previous : initial)
      save(key, state.value)
      state.subscribe { |value| save(key, value) }
      state
    end

    private

    def save(key, value)
      raise ArgumentError, "only scalar reload state supported" unless Reload.scalar?(value)
      raise ArgumentError, "reload state too large" if value.is_a?(String) && value.bytesize > LIMIT

      next_values = @values.merge(key => value)
      message = JSON.generate(next_values) + "\n"
      raise ArgumentError, "reload state too large" if message.bytesize > LIMIT

      @io.write(message)
      @values = next_values
    end
  end
end
