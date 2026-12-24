# frozen_string_literal: true

module GPUI
  class Document < State
    Search = Data.define(:query, :range, :revision)
    MAX_FILE_BYTES = 1_048_576
    private_constant :MAX_FILE_BYTES, :Search

    attr_reader :name

    def self.import(path:)
      raise TypeError, "expected a String path" unless path.is_a?(String)
      raise ArgumentError, "expected a regular file" unless File.lstat(path).file?
      unless File.const_defined?(:NOFOLLOW) && File.const_defined?(:NONBLOCK)
        raise IOError, "safe file import unavailable"
      end

      data = File.open(path, File::RDONLY | File::NOFOLLOW | File::NONBLOCK) do |file|
        stat = file.stat
        raise ArgumentError, "expected a regular file" unless stat.file?
        raise ArgumentError, "text exceeds 1 MiB" if stat.size > MAX_FILE_BYTES

        file.binmode.read(MAX_FILE_BYTES + 1) || +""
      end
      raise ArgumentError, "text exceeds 1 MiB" if data.bytesize > MAX_FILE_BYTES

      data.force_encoding(Encoding::UTF_8)
      raise ArgumentError, "expected UTF-8 text" unless data.valid_encoding? && !data.include?("\0")

      new(name: File.basename(path), text: data)
    end

    def export_copy(path:)
      raise TypeError, "expected a String path" unless path.is_a?(String)

      content = value
      raise ArgumentError, "text exceeds 1 MiB" if content.bytesize > MAX_FILE_BYTES
      raise ArgumentError, "expected UTF-8 text" if content.include?("\0")

      File.open(path, File::WRONLY | File::CREAT | File::EXCL, 0o600) do |file|
        bytes = file.binmode.write(content)
        raise IOError, "incomplete copy" unless bytes == content.bytesize

        bytes
      end
    end

    def initialize(name:, text: "")
      @name = utf8(name)
      raise ArgumentError, "expected a document name" if @name.empty?

      @saved = State.new(utf8(text))
      @undo = []
      @redo = []
      @search = State.new(Search.new(nil, nil, 0))
      super(@saved.value)
    end

    alias text value
    alias assign_state value=
    private :assign_state

    def value=(content)
      write(utf8(content), @undo, :edit)
    end
    alias text= value=

    def dirty? = value != @saved.value
    # A memoized toolbar must subscribe to the same edits as the text view.
    def undo?
      value
      !@undo.empty?
    end

    def redo?
      value
      !@redo.empty?
    end

    def line_count = value.count("\n") + 1
    def save = @saved.value = value

    def undo
      return false unless undo?

      write(@undo.last, @redo, :undo)
      true
    end

    def redo
      return false unless redo?

      write(@redo.last, @undo, :redo)
      true
    end

    def selection = @search.value.range
    def search_revision = @search.value.revision

    def find(query)
      locate(needle(query), 0)
    end

    def find_next
      current = @search.value
      return unless current.query

      locate(current.query, current.range&.end || 0)
    end

    def find_previous
      current = @search.value
      return unless current.query

      before = current.range&.begin
      range = previous_match(current.query, before) if before
      range ||= previous_match(current.query, boundaries.length - 1)
      @search.value = Search.new(current.query, range, search_revision + 1)
      range
    end

    def go_to(line:, column: 1)
      raise TypeError, "expected integer coordinates" unless line.is_a?(Integer) && column.is_a?(Integer)
      raise ArgumentError, "line and column start at 1" unless line.positive? && column.positive?

      start = 0
      (line - 1).times do
        newline = value.byteindex("\n", start)
        raise ArgumentError, "line beyond document" unless newline

        start = newline + 1
      end
      newline = value.byteindex("\n", start)
      finish = newline || value.bytesize
      finish -= 1 if newline && finish > start && value.getbyte(finish - 1) == 13
      index = boundaries.bsearch_index { |byte| byte >= start } + column - 1
      if index >= boundaries.length || boundaries.fetch(index) > finish
        raise ArgumentError, "column beyond line"
      end

      range = index...index
      @search.value = Search.new(@search.value.query, range, search_revision + 1)
      range
    end

    def replace(replacement)
      bytes = byte_selection
      return false unless bytes && bytes.first < bytes.last

      self.value = value.byteslice(0...bytes.first) + utf8(replacement) + value.byteslice(bytes.last..)
      true
    end

    def replace_all(query, replacement)
      term = needle(query)
      replacement = utf8(replacement)
      result = +""
      count = 0
      index = 0
      offset = 0
      while (match = next_match(term, index))
        result << value.byteslice(offset...boundaries.fetch(match.begin)) << replacement
        index = match.end
        offset = boundaries.fetch(index)
        count += 1
      end
      self.value = result << value.byteslice(offset..) if count.positive?
      count
    end

    # GPUI uses UTF-8 byte positions. Public selection uses grapheme offsets.
    def byte_selection
      range = selection
      return unless range

      [boundaries.fetch(range.begin), boundaries.fetch(range.end)]
    end

    private

    def write(content, destination, operation)
      old = value
      return content if content == old

      GPUI.batch do
        assign_state(content)
        @boundaries = nil
        @search.value = @search.value.with(range: nil) if selection
        case operation
        when :edit then @redo.clear
        when :undo then @undo.pop
        when :redo then @redo.pop
        end
        destination.shift if destination.length == 100
        destination << old
      end
      content
    end

    def utf8(text)
      raise TypeError, "expected String" unless text.is_a?(String)

      copy = text.encode(Encoding::UTF_8)
      raise ArgumentError, "expected valid UTF-8" unless copy.valid_encoding?

      copy.freeze
    end

    def needle(query)
      term = utf8(query)
      raise ArgumentError, "empty search" if term.empty?

      term
    end

    def locate(term, start)
      range = next_match(term, start)
      range ||= next_match(term, 0) if start.positive?
      @search.value = Search.new(term, range, search_revision + 1)
      range
    end

    # Only complete graphemes are editable. Avoid an array slice at every
    # candidate and keep the byte offsets for repeated finds and repaints.
    def next_match(term, start)
      from = start.zero? ? 0 : boundaries.fetch(start)
      while (offset = value.byteindex(term, from))
        positions = boundaries
        first = positions.bsearch_index { |byte| byte >= offset }
        finish = offset + term.bytesize
        if positions[first] == offset
          last = positions.bsearch_index { |byte| byte >= finish }
          return first...last if positions[last] == finish

          first += 1
        end
        from = positions.fetch(first)
      end
      nil
    end

    def previous_match(term, before)
      positions = boundaries
      last_byte = positions.fetch(before) - term.bytesize
      return if last_byte.negative?

      # byterindex requires a codepoint boundary, even when the match is absent.
      from = positions.bsearch_index { |byte| byte > last_byte } - 1
      while from >= 0 && (offset = value.byterindex(term, positions.fetch(from)))
        first = positions.bsearch_index { |byte| byte >= offset }
        finish = offset + term.bytesize
        if positions[first] == offset
          last = positions.bsearch_index { |byte| byte >= finish }
          return first...last if positions[last] == finish
        end
        from = first - 1
      end
      nil
    end

    def boundaries
      @boundaries ||= begin
        offsets = [0]
        value.each_grapheme_cluster { |cluster| offsets << offsets.last + cluster.bytesize }
        offsets.freeze
      end
    end
  end
end
