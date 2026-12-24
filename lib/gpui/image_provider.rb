# frozen_string_literal: true

module GPUI
  ImageAsset = Data.define(:bytes) do
    def initialize(bytes:)
      raise TypeError, "expected encoded image bytes" unless bytes.is_a?(String)
      raise ArgumentError, "invalid image asset size" unless bytes.bytesize.between?(1, 4_194_304)

      super(bytes: bytes.b.freeze)
    end

    def key
      require "digest/sha2"
      "memory:#{Digest::SHA256.hexdigest(bytes)}".freeze
    end
  end

  CachePixels = Data.define(:width, :height, :bgra) do
    def initialize(width:, height:, bgra:)
      unless width.is_a?(Integer) && height.is_a?(Integer) && width.positive? && height.positive? &&
             bgra.is_a?(String) && bgra.bytesize == width * height * 4
        raise ArgumentError, "invalid BGRA image dimensions or buffer"
      end

      super(width:, height:, bgra: bgra.b.freeze)
    end
  end
  CachedImage = Data.define(:pixels, :style)

  class ImageProvider
    attr_reader :store, :capacity

    def initialize(store: ImageStore.new, capacity: 256, &resolver)
      raise TypeError, "expected ImageStore" unless store.is_a?(ImageStore)
      raise ArgumentError, "expected capacity in 1..4096" unless capacity.is_a?(Integer) && capacity.between?(1, 4096)

      @store = store
      @capacity = capacity
      @generation = GPUI.state(0)
      @resolver = resolver
    end

    def resolve(name, registry: nil)
      raise TypeError, "expected ImageRegistry" unless registry.nil? || registry.is_a?(ImageRegistry)

      path = source(name)
      return path if path.is_a?(ImageAsset)
      raise ArgumentError, "expected local image file" unless File.file?(path)

      loader = registry&.loader_for(path)
      return path unless loader

      bytes = loader.call(path)
      raise ArgumentError, "image loader declined the file" if bytes.nil?

      ImageAsset.new(bytes)
    end

    def load(name, registry: nil) = store.load(resolve(name, registry:))
    def remove(name, registry: nil) = store.remove(resolve(name, registry:))
    def generation = @generation.value

    def invalidate
      @generation.value += 1
      nil
    end

    # The builder owns missing-file fallback; explicit requests require an existing file.
    private def source(name)
      return name if name.is_a?(ImageAsset)
      raise TypeError, "expected image name or path" unless name.is_a?(String) || name.is_a?(Symbol)

      key = store.__send__(:local_name, name.to_s)
      result = @resolver ? @resolver.call(name.is_a?(Symbol) ? name : key) : name
      result.is_a?(ImageAsset) ? result : store.__send__(:local_path, result)
    end
  end

  class Builder
    def cached_image(pixels, style: nil)
      raise TypeError, "expected CachePixels" unless pixels.is_a?(CachePixels)

      append(CachedImage.new(pixels, Style.new.merge(style)))
    end
  end
end
