# frozen_string_literal: true

module GPUI
  PixelSurface = Data.define(:width, :height, :nv12, :fit, :size)

  # Valid only for the block passed to PixelBuffer#with_native, on its thread.
  class NativePixelBuffer
    attr_reader :width, :height

    def initialize(width, height, ticket)
      @width = width
      @height = height
      @ticket = ticket
      @thread = Thread.current
      freeze
    end
    private_class_method :new

    def closed? = @ticket.empty?

    private def token
      raise IOError, "native pixel buffer expired" if closed?
      raise ThreadError, "native pixel buffer belongs to another thread" unless Thread.current.equal?(@thread)

      @ticket.first
    end
  end

  NativePixelSurface = Data.define(:buffer, :fit, :size)

  # Owned full-range NV12. No borrowed addresses survive construction.
  class PixelBuffer
    attr_reader :width, :height, :nv12

    def initialize(width:, height:, nv12:)
      PixelBuffer.validate_size(width, height)
      raise TypeError, "expected String NV12 data" unless nv12.is_a?(String)
      unless nv12.bytesize == width * height * 3 / 2
        raise ArgumentError, "expected tightly packed NV12 luma and interleaved CbCr planes"
      end

      @width = width
      @height = height
      @nv12 = nv12.b.freeze
      freeze
    end

    def with_native
      raise ArgumentError, "expected a block for the native pixel buffer" unless block_given?

      Checkout.load_native
      GPUI.__send__(:native_with_surface, width, height, nv12) do |token|
        # All copies share the same lifetime; a retained Ruby object cannot
        # silently start referring to the next allocation.
        ticket = [token]
        begin
          yield NativePixelBuffer.__send__(:new, width, height, ticket)
        ensure
          ticket.clear
        end
      end
    end

    def self.from_planes(width:, height:, luma:, chroma:, luma_stride: width, chroma_stride: width)
      validate_size(width, height)
      y = pack_plane(luma, width, height, luma_stride)
      uv = pack_plane(chroma, width, height / 2, chroma_stride)
      new(width:, height:, nv12: y << uv)
    end

    def self.validate_size(width, height)
      unless width.is_a?(Integer) && height.is_a?(Integer)
        raise TypeError, "expected Integer surface dimensions"
      end
      # Bound the combined allocation, not each plane to thumbnail dimensions.
      unless [width, height].all? { |n| n.even? && n.between?(2, 16_384) } && width * height <= 8192 * 4320
        raise ArgumentError, "expected even dimensions within 2..16384 and at most 8192×4320 pixels"
      end
    end

    def self.pack_plane(plane, width, rows, stride)
      raise TypeError, "expected String plane and Integer stride" unless plane.is_a?(String) && stride.is_a?(Integer)

      # A borrowed final row may not include its trailing padding.
      if stride < width || !plane.bytesize.between?(stride * (rows - 1) + width, stride * rows)
        raise ArgumentError, "invalid NV12 plane size or stride"
      end
      return plane.b if width == stride

      data = String.new(capacity: width * rows, encoding: Encoding::BINARY)
      rows.times { |row| data << plane.byteslice(row * stride, width).b }
      data
    end
    private_class_method :pack_plane
  end

  class Builder
    def surface(buffer = nil, fit: :contain, size: nil, **packed)
      unless buffer.nil? || packed.empty?
        raise ArgumentError, "pass either a PixelBuffer or width, height and nv12"
      end
      buffer = PixelBuffer.new(**packed) if buffer.nil?
      unless buffer.is_a?(PixelBuffer) || buffer.is_a?(NativePixelBuffer)
        raise TypeError, "expected PixelBuffer or NativePixelBuffer"
      end

      Image.validate_fit(fit)
      unless size.nil? || (size.is_a?(Array) && size.size == 2 && size.all? { |v| v.is_a?(Integer) && v.between?(1, 65535) })
        raise ArgumentError, "expected positive surface display dimensions up to 65535"
      end
      display = size&.dup&.freeze
      if buffer.is_a?(NativePixelBuffer)
        buffer.__send__(:token)
        append(NativePixelSurface.new(buffer, fit, display))
      else
        append(PixelSurface.new(buffer.width, buffer.height, buffer.nv12, fit, display))
      end
    end
  end
end
