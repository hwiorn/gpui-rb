# frozen_string_literal: true

require "json"

module GPUI
  class JsonStore
    class Conflict < IOError; end

    # Older json releases otherwise silently discard duplicate object members.
    class Members < Hash
      def []=(key, value)
        raise ArgumentError, "duplicate JSON member" if key?(key)

        super
      end
    end
    private_constant :Members

    MAX_DEPTH = 64
    private_constant :MAX_DEPTH

    attr_reader :path

    def initialize(path, format:, max_bytes: 1_048_576)
      raise ArgumentError, "expected a file path" unless path.is_a?(String) && !path.empty?
      unless max_bytes.is_a?(Integer) && max_bytes.between?(1, 64 * 1_048_576)
        raise ArgumentError, "max_bytes must be 1..67108864"
      end

      @path = File.expand_path(path).freeze
      @format = utf8(format).dup.freeze
      raise ArgumentError, "expected a format identifier" if @format.strip.empty?

      @max_bytes = max_bytes
      @revision = nil
    end

    def read
      locked(File::LOCK_SH) do |file|
        bytes = load_bytes(file)
        data = decode(bytes)
        @revision = revision(file.stat, bytes)
        data
      end
    end

    def write(data)
      raise ArgumentError, "expected a JSON object" unless data.is_a?(Hash)

      require "tempfile"
      bytes = encode(data)
      Tempfile.create([".gpui-", ".tmp"], File.dirname(path)) do |tmp|
        tmp.binmode
        raise IOError, "short write" unless tmp.write(bytes) == bytes.bytesize

        tmp.flush
        tmp.fsync
        next_revision = revision(tmp.stat, bytes)
        tmp.close
        if @revision
          replace(tmp.path)
        else
          create(tmp.path)
        end
        @revision = next_revision
      end
      bytes.bytesize
    end

    private

    def create(source)
      one_writer { File.link(source, path) }
    rescue Errno::EEXIST
      raise Conflict, "refusing to overwrite an existing file"
    end

    def replace(source)
      one_writer do
        locked(File::LOCK_EX) do |file|
          stat = file.stat
          if stat.size > @max_bytes || @revision != revision(stat, load_bytes(file))
            raise Conflict, "file changed since last read or write"
          end

          verify_path(file.stat)
          File.rename(source, path) unless RegularFile::WINDOWS
        end
        replace_closed(source) if RegularFile::WINDOWS
      end
    rescue Errno::ENOENT, Errno::ELOOP
      raise Conflict, "file removed or replaced"
    end

    def replace_closed(source)
      File.rename(source, path)
    rescue Errno::EACCES
      raise Conflict, "file is open elsewhere or may not be replaced"
    end

    # Windows replaces only files that nobody has open, so the lock on the file itself ends
    # just before. A lock file in the same directory keeps other stores out, whatever path or
    # user they come from.
    def one_writer
      return yield unless RegularFile::WINDOWS

      # A long name still has to fit with the suffix. Names that share their start only meet a busy file.
      guard = File.join(File.dirname(path), ".#{File.basename(path)[0, 100]}.gpui-lock")
      begin
        File.open(guard, File::RDWR | File::CREAT, 0o600) do |lock|
          raise Conflict, "file is busy" unless lock.flock(File::LOCK_EX | File::LOCK_NB)

          yield
        end
      ensure
        remove_guard(guard)
      end
    end

    # Windows refuses to delete the file while another store has it open.
    def remove_guard(guard)
      File.delete(guard)
    rescue Errno::EACCES, Errno::ENOENT
      nil
    end

    def revision(stat, bytes)
      require "digest/sha2"
      [*RegularFile.identity(stat), Digest::SHA256.digest(bytes)]
    end

    def verify_path(stat)
      current = File.lstat(path)
      unless current.file? && RegularFile.identity(current) == RegularFile.identity(stat)
        raise Conflict, "file replaced or not a regular file"
      end
    end

    def locked(mode)
      RegularFile.open(path, Conflict.new("expected a regular file")) do |file|
        raise Conflict, "file is busy" unless file.flock(mode | File::LOCK_NB)

        # A previous writer may have replaced the inode before the lock.
        verify_path(file.stat)
        yield file
      end
    end

    def load_bytes(file)
      bytes = file.binmode.read(@max_bytes + 1) || +""
      raise ArgumentError, "JSON exceeds max_bytes" if bytes.bytesize > @max_bytes

      bytes.force_encoding(Encoding::UTF_8)
    end

    def decode(bytes)
      reject_comments(utf8(bytes))
      parsed = JSON.parse(bytes, max_nesting: MAX_DEPTH, allow_duplicate_key: false,
                          allow_nan: false, allow_comments: false, object_class: Members)
      unless parsed.is_a?(Hash) && parsed.size == 3 && parsed["format"] == @format &&
          parsed["version"].eql?(1) && parsed["data"].is_a?(Hash)
        raise ArgumentError, "wrong format, version, or data object"
      end

      validate(parsed, MAX_DEPTH, [@max_bytes]).fetch("data")
    rescue JSON::ParserError => error
      raise ArgumentError, "invalid JSON: #{error.message}"
    end

    # Some json 2.x parsers accept comments even with allow_comments: false.
    def reject_comments(bytes)
      return unless bytes.include?("/")

      quoted = escaped = false
      bytes.each_byte do |byte|
        if escaped
          escaped = false
        elsif quoted && byte == 92
          escaped = true
        elsif byte == 34
          quoted = !quoted
        elsif !quoted && byte == 47
          raise ArgumentError, "unexpected slash outside a JSON string"
        end
      end
    end

    def encode(data)
      envelope = { "format" => @format, "version" => 1, "data" => data }
      envelope = validate(envelope, MAX_DEPTH, [@max_bytes])
      bytes = JSON.generate(envelope, max_nesting: MAX_DEPTH, allow_nan: false)
      raise ArgumentError, "JSON exceeds max_bytes" if bytes.bytesize > @max_bytes

      bytes
    end

    def utf8(string)
      unless string.is_a?(String) && (string.ascii_only? || string.encoding == Encoding::UTF_8 && string.valid_encoding?)
        raise ArgumentError, "expected a valid UTF-8 string"
      end
      string
    end

    # Bound traversal before generation, including cyclic or highly shared inputs.
    def validate(value, depth, remaining)
      remaining[0] -= value.is_a?(String) ? value.bytesize + 2 : 1
      raise ArgumentError, "JSON exceeds max_bytes" if remaining[0].negative?

      case value
      when Hash, Array
        raise ArgumentError, "JSON nesting too deep" if depth.zero?

        if value.is_a?(Hash)
          value.each_with_object({}) do |(key, item), result|
            name = validate(utf8(key), depth - 1, remaining)
            raise ArgumentError, "duplicate JSON member" if result.key?(name)

            result[name] = validate(item, depth - 1, remaining)
          end
        else
          value.map { |item| validate(item, depth - 1, remaining) }
        end
      when String then utf8(value)
      when Float
        raise ArgumentError, "non-finite number" unless value.finite?

        value
      when Integer, true, false, nil then value
      else raise ArgumentError, "unsupported JSON value"
      end
    end
  end
end
