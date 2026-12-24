# frozen_string_literal: true

module GPUI
  BoundFocus = Data.define(:control, :owner)
  private_constant :BoundFocus

  module FocusKeys
    private def normalize_focus_key(key)
      case key
      when nil, Symbol, Integer, BoundFocus then key
      when String
        raise ArgumentError, "invalid focus key" unless key.valid_encoding? && !key.strip.empty?

        key.dup.freeze
      else
        raise TypeError, "expected String, Symbol or Integer focus key"
      end
    end
  end

  private_constant :FocusKeys
end
