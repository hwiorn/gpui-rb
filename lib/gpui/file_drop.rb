# frozen_string_literal: true

module GPUI
  FileDrop = Data.define(:on_drop, :child, :on_file_drop_exit)

  class Builder
    def file_drop(on_drop:, on_file_drop_exit: nil, style: nil, &block)
      raise TypeError, "expected a file drop callback" unless on_drop.is_a?(Proc)

      unless on_file_drop_exit.nil? || on_file_drop_exit.is_a?(Proc)
        raise TypeError, "expected file drop exit callback"
      end
      child = Builder.layout(:column, 0, @button_style, Style.new.merge(style), &block)
      append(FileDrop.new(on_drop, child, on_file_drop_exit))
    end
  end

  class Session
    def drop_files(id, paths)
      callback = @file_drops[id]&.first
      return JSON.generate(patch: []) unless callback
      raise TypeError, "expected paths" unless paths.is_a?(Array)
      raise ArgumentError, "expected 1..1024 files" unless paths.size.between?(1, 1024)
      snapshot = paths.map do |path|
        raise TypeError, "expected a path string" unless path.is_a?(String)
        text = path.dup.force_encoding(Encoding::UTF_8)
        if !text.valid_encoding? || text.include?("\0") || !text.bytesize.between?(1, 32_768)
          raise ArgumentError, "invalid path"
        end
        text.freeze
      end.freeze
      in_window { callback.call(snapshot) }
      update(nil)
    end

    def file_drop_exit(id)
      callback = @file_drops[id]&.last
      return JSON.generate(patch: []) unless callback

      in_window { callback.call }
      update(nil)
    end

    private

    def encode_file_drop(node)
      id = @file_drops.register([node.on_drop, node.on_file_drop_exit])
      { kind: :file_drop, id:, track_exit: !node.on_file_drop_exit.nil?, child: encode(node.child) }
    end
  end

  def self.dispatch_files(route, id, paths)
    @windows.fetch(route).drop_files(id, paths)
  rescue Exception => error # Preserve identity across the native event loop.
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_files
end
