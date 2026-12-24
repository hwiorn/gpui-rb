# frozen_string_literal: true

module GPUI
  # Cache validated local image descriptors, not GPUI's decoded GPU textures.
  class GalleryCache
    attr_reader :hits, :misses

    def initialize(capacity:)
      raise ArgumentError, "capacity must be positive" unless capacity.is_a?(Integer) && capacity.positive?

      @capacity = capacity
      @items = {}
      @hits = @misses = 0
    end

    def fetch(path)
      raise TypeError, "expected String path" unless path.is_a?(String)
      key = File.expand_path(path)
      if (cached = @items.delete(key))
        @hits += 1
        return @items[key] = cached
      end

      item = GPUI.build { |ui| ui.image(key) }.children.fetch(0)
      @items.shift if @items.size == @capacity
      @misses += 1
      @items[key] = item
    end

    def clear
      @items.clear
      nil
    end

    def size
      @items.size
    end
  end

  class Builder
    def gallery_image(image, style: nil)
      raise TypeError, "expected GPUI::Image" unless image.is_a?(Image)

      append(style ? image.with(style: image.style.merge(style)) : image)
    end

    def gif(path, **options)
      raise TypeError, "expected String path" unless path.is_a?(String)
      raise ArgumentError, "expected local GIF" unless File.extname(path).casecmp?(".gif")

      image(path, **options)
    end
  end
end
