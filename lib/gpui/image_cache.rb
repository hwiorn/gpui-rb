# frozen_string_literal: true

require_relative "image_store"

module GPUI
  ImageCache = Data.define(:key, :generation, :child, :capacity, :store) do
    def self.validate_key(key)
      unless key.is_a?(String) || key.is_a?(Symbol)
        raise ArgumentError, "image cache key must be a String or Symbol"
      end
      name = key.to_s.dup.force_encoding(Encoding::UTF_8)
      unless name.valid_encoding? && name.bytesize.between?(1, 128) && !name.match?(/[[:cntrl:]]/) && !name.strip.empty?
        raise ArgumentError, "invalid image cache key"
      end
      name.freeze
    end
  end

  class Builder
    def image_cache(key, generation: 0, capacity: nil, store: nil, &block)
      if key.is_a?(ImageProvider)
        if !capacity.nil? || !store.nil? || generation != 0
          raise ArgumentError, "configure store, capacity and invalidation on the provider"
        end
        child = Builder.layout(:column, 0, @button_style, Style.new, &block)
        return append(ImageCache.new(key, key.generation, child, key.capacity, key.store))
      end

      name = ImageCache.validate_key(key)
      raise TypeError, "expected ImageStore" unless store.nil? || store.is_a?(ImageStore)

      capacity = 4096 if store && capacity.nil?
      unless capacity.nil? || (capacity.is_a?(Integer) && capacity.between?(1, 4096))
        raise ArgumentError, "image cache capacity must be 1..4096"
      end
      unless generation.is_a?(Integer) && generation.between?(0, 2**64 - 1)
        raise ArgumentError, "image cache generation must be an unsigned 64-bit integer"
      end
      child = Builder.layout(:column, 0, @button_style, Style.new, &block)
      append(ImageCache.new(name, generation, child, capacity, store))
    end
  end

  class Session
    private def encode_cache(node)
      if node.key.is_a?(ImageProvider)
        store = @image_stores.provider(node.key)
        return { kind: :image_cache, key: "provider-#{store.fetch(:owner)}", generation: node.generation,
                 capacity: node.capacity, store:, child: encode(node.child) }
      end

      raise ArgumentError, "duplicate image cache key: #{node.key}" if @image_cache_keys.key?(node.key)

      @image_cache_keys[node.key] = true
      store = @image_stores.register(node) if node.store
      { kind: :image_cache, key: node.key, generation: node.generation, capacity: node.capacity,
        store:, child: encode(node.child) }.compact
    end
  end
end
