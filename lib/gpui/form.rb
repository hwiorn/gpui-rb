# frozen_string_literal: true

module GPUI
  module FormText
    def self.copy(text, blank: true)
      raise TypeError, "expected String" unless text.is_a?(String)
      unless text.valid_encoding? && (text.encoding == Encoding::UTF_8 || text.ascii_only?)
        raise ArgumentError, "expected UTF-8 text"
      end

      result = String.new(text, encoding: Encoding::UTF_8).freeze
      raise ArgumentError, "expected nonempty text" if !blank && result.match?(/\A[[:space:]]*\z/)

      result
    end
  end
  private_constant :FormText

  class Field < State
    def initialize(value = "", required: false)
      raise TypeError, "required must be boolean" unless required.equal?(true) || required.equal?(false)

      super(FormText.copy(value))
      @touched = State.new(false)
      @required = State.new(required ? "Required" : "")
      @validators = State.new([])
      @validation = GPUI.computed { check }
    end

    def value=(text)
      GPUI.batch do
        super(FormText.copy(text))
        reveal
      end
    end

    def required(message = "Required")
      @required.value = FormText.copy(message, blank: false)
      self
    end

    def validate(&validator)
      raise ArgumentError, "validator required" unless validator

      @validators.value = @validators.value + [validator]
      self
    end

    def error
      validation_error if @touched.value
    end

    def valid?
      validation_error.nil?
    end

    def validation_error
      @validation.value
    end

    def reveal
      @touched.value = true
    end

    def restore(text)
      GPUI.batch do
        self.value = text
        @touched.value = false
      end
    end

    private

    def check
      text = value
      message = @required.value
      return message if !message.empty? && text.match?(/\A[[:space:]]*\z/)

      @validators.value.each do |validator|
        problem = validator.call(text)
        return FormText.copy(problem, blank: false) unless problem.nil?
      end
      nil
    end
  end

  class Form
    def initialize(**values)
      unless !values.empty? && values.keys.all? { |key| key.is_a?(Symbol) && !key.to_s.strip.empty? }
        raise ArgumentError, "expected named symbol fields"
      end

      @fields = values.transform_values { |text| Field.new(text) }.freeze
      @baseline = State.new(self.values)
    end

    def [](name)
      @fields.fetch(name)
    end

    def values
      @fields.transform_values(&:value).freeze
    end

    def errors
      @fields.transform_values(&:validation_error).compact.freeze
    end

    def dirty?
      values != @baseline.value
    end

    def valid?
      errors.empty?
    end

    def load(**values)
      unless values.size == @fields.size && values.keys.all? { |key| @fields.key?(key) }
        raise ArgumentError, "expected exactly the declared fields"
      end

      checked = values.transform_values { |text| FormText.copy(text) }
      GPUI.batch do
        @baseline.value = checked
        reset
      end
    end

    def reset
      baseline = @baseline.value
      GPUI.batch { @fields.each { |name, field| field.restore(baseline.fetch(name)) } }
      self
    end

    def submit
      raise ArgumentError, "submit block required" unless block_given?

      GPUI.batch { @fields.each_value(&:reveal) }
      return false unless valid?

      accepted = values
      yield accepted
      @baseline.value = accepted
      true
    end
  end

  class Builder
    def field(label, field, placeholder: "", hint: nil, style: nil, on_change: nil, on_submit: nil,
              multiline: false, wrap: false, read_only: false, visible_lines: nil)
      raise TypeError, "expected GPUI::Field" unless field.is_a?(Field)

      label = FormText.copy(label, blank: false)
      hint = FormText.copy(hint, blank: false) unless hint.nil?
      column(gap: 3) do |group|
        group.text(label, weight: :bold)
        group.input(field, placeholder:, style:, on_change:, on_submit:, multiline:, wrap:, read_only:, visible_lines:)
        if (problem = field.error)
          group.text(problem, weight: :bold)
        elsif hint
          group.text(hint)
        end
      end
    end
  end
end
