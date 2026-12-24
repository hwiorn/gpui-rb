# frozen_string_literal: true
module GPUI
  Input = Data.define(:state, :placeholder, :multiline, :style, :wrap, :read_only, :on_change, :on_submit, :highlights, :visible_lines, :line_numbers, :focus_key)

  class Builder
    INPUT_STYLE = Style.new(background: "#ffffff", color: "#202124")
    private_constant :INPUT_STYLE

    def input(state, placeholder: "", multiline: false, style: nil, wrap: false, read_only: false,
              on_change: nil, on_submit: nil, highlights: nil, visible_lines: nil, line_numbers: false, focus_key: nil)
      unless state.is_a?(State) && state.value.is_a?(String)
        raise TypeError, "input requires State[String]"
      end
      raise TypeError, "placeholder must be a String" unless placeholder.is_a?(String)

      raise TypeError, "expected boolean multiline" unless multiline.equal?(true) || multiline.equal?(false)

      raise TypeError, "expected boolean wrap" unless wrap.equal?(true) || wrap.equal?(false)
      raise TypeError, "expected boolean read_only" unless read_only.equal?(true) || read_only.equal?(false)
      raise ArgumentError, "wrap requires multiline" if wrap && !multiline
      raise TypeError, "expected boolean line_numbers" unless line_numbers.equal?(true) || line_numbers.equal?(false)
      unless visible_lines.nil?
        raise TypeError, "expected Integer visible_lines" unless visible_lines.is_a?(Integer)
        raise ArgumentError, "expected visible_lines in 1..100" unless visible_lines.between?(1, 100)
      end
      raise ArgumentError, "editor options require multiline" if (line_numbers || visible_lines) && !multiline

      [on_change, on_submit, highlights].each do |handler|
        raise TypeError, "expected input callback proc" unless handler.nil? || handler.is_a?(Proc)
      end

      append(Input.new(state, placeholder.dup.freeze, multiline, INPUT_STYLE.merge(style),
                       wrap, read_only, on_change, on_submit, input_highlights(state.value, highlights), visible_lines, line_numbers, normalize_focus_key(focus_key)))
    end

    private

    def input_highlights(value, callback)
      return [].freeze if callback.nil? || value.empty?

      source = value.encode(Encoding::UTF_8).freeze
      inline = Inline.new
      callback.call(source, inline)
      spans = inline.finish
      unless spans.map(&:content).join == source
        raise ArgumentError, "highlights must reproduce the input exactly"
      end

      # Verify boundaries in one forward pass; emoji and combining marks can span several scalars.
      clusters = source.each_grapheme_cluster
      boundary = 0
      offset = 0
      spans.map do |span|
        offset += span.content.bytesize
        boundary += clusters.next.bytesize while boundary < offset
        raise ArgumentError, "highlight splits a grapheme" unless boundary == offset

        { end: offset, color: span.color, weight: span.weight, italic: span.italic }.freeze
      end.freeze
    end
  end

  class Session
    def document_history(id, redo_edit)
      input = input_for(id)
      raise IndexError, "unknown document" unless input&.state.is_a?(Document)
      raise ArgumentError, "read-only input" if input.read_only

      in_window do
        changed = redo_edit ? input.state.redo : input.state.undo
        input.on_change&.call(input.state.value) if changed
      end
      snapshot
    end
  end

  def self.dispatch_document_history(window, id, redo_edit)
    @windows.fetch(window).document_history(id, redo_edit)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_document_history

  def self.dispatch_edit(window, id, value, submit = false)
    session = @windows.fetch(window)
    submit ? session.submit(id) : session.edit(id, value)
  rescue Exception => error # Retain the original exception until Ruby resumes.
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_edit
end
