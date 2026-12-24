# frozen_string_literal: true

module GPUI
  class Commands
    MODIFIERS = %w[cmd ctrl alt shift].freeze
    Entry = Data.define(:action) do
      def click(_event = nil)
        action.call
      end
    end
    # Keys that need no modifier, because they type nothing.
    FUNCTION_KEYS = (1..35).map { |n| "f#{n}" }.freeze
    NAMED_KEYS = %w[enter escape space backspace delete insert up down left right home end pageup pagedown].freeze
    # Stands for the missing shortcut of a command. No key can produce it.
    UNBOUND = "command:"
    private_constant :Entry, :FUNCTION_KEYS, :NAMED_KEYS, :UNBOUND

    def initialize
      @actions = {}
      @bindings = {}
    end

    def register(name, shortcut: nil, &action)
      raise TypeError, "expected Symbol name" unless name.is_a?(Symbol)
      raise ArgumentError, "missing command handler" unless action
      raise ArgumentError, "duplicate command: #{name}" if @actions.key?(name)

      key = shortcut.nil? ? "#{UNBOUND}#{name}" : normalize(shortcut)
      raise ArgumentError, "duplicate shortcut: #{key}" if @bindings.key?(key)

      @bindings[key] = @actions[name] = Entry.new(action)
      self
    end

    def dispatch(name)
      @actions.fetch(name).click
    end

    # Every command with its normalized shortcut or nil, for a palette or a help page.
    def shortcuts
      menu_shortcuts.transform_values { |key| key unless key.start_with?(UNBOUND) }.freeze
    end

    def bind_to(handlers, disabled = [])
      @bindings.except(*disabled).transform_values do |entry|
        handlers << entry
        handlers.length - 1
      end
    end

    private

    def normalize(shortcut)
      raise TypeError, "expected String shortcut" unless shortcut.is_a?(String)

      shortcut = shortcut.downcase
      # The key itself can be a dash, as in cmd--.
      *parts, key = shortcut.end_with?("--") ? [*shortcut.delete_suffix("--").split("-", -1), "-"] : shortcut.split("-", -1)
      modifiers = MODIFIERS & parts
      known = FUNCTION_KEYS.include?(key) ||
              (modifiers.intersect?(%w[ctrl cmd]) && (NAMED_KEYS.include?(key) || key.to_s.match?(/\A[!-~]\z/)))
      unless known && parts.length == modifiers.length
        raise ArgumentError, "expected a function key, or cmd or ctrl and one key, optionally alt and shift"
      end
      if modifiers.include?("shift") && key.match?(/\A[^a-z]\z/)
        raise ArgumentError, "write the character shift produces instead of #{shortcut.inspect}"
      end

      (modifiers << key).join("-")
    end
  end
end
