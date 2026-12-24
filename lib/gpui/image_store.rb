# frozen_string_literal: true

require_relative "image_provider"

module GPUI
  ImageEntry = Data.define(:path, :status, :error, :pixels)
  ImageStoreSnapshot = Data.define(:length, :empty, :entries) do
    def empty? = empty
  end

  class ImageCacheItem
    attr_reader :path

    def initialize(store, path)
      raise TypeError, "expected ImageStore" unless store.is_a?(ImageStore)

      @store = store
      @path = store.__send__(:enqueue_load, path)
      freeze
    end

    # A peek never starts a request or subscribes a rendering view.
    def get = @store.__send__(:peek, @path)
    def use_image = @store.snapshot&.entries&.[](@path)
  end

  class ImageStore
    def initialize
      @requests = GPUI.state([])
      @observed = GPUI.state([])
      @acknowledged = 0
    end

    def snapshot = @observed.value.first
    def length = snapshot&.length
    def empty? = snapshot&.empty?
    def load(path) = ImageCacheItem.new(self, path)
    def remove(path) = enqueue(:remove, cache_key(path))
    def remove_asset(path) = enqueue(:remove_asset, local_path(path))
    def clear = enqueue(:clear)

    def [](path)
      key = cache_key(path)
      snapshot&.entries&.[](key)
    end

    private

    def initialize_copy(_original)
      raise TypeError, "image stores cannot be copied; create a new store"
    end

    def cache_key(path)
      return path.key if path.is_a?(ImageAsset)
      return path.dup.freeze if path.is_a?(String) && path.match?(/\Amemory:[0-9a-f]{64}\z/)

      local_path(path)
    end

    def local_name(path)
      raise TypeError, "expected String image path" unless path.is_a?(String)

      path = path.dup.force_encoding(Encoding::UTF_8)
      unless path.valid_encoding? && !path.strip.empty? && !path.match?(/[[:cntrl:]]|:\/\//) &&
             !path.match?(/\A(?![a-z]:[\\\/])[a-z][a-z0-9+.-]*:/i)
        raise ArgumentError, "expected a local image path"
      end
      raise ArgumentError, "image path exceeds 4096 bytes" if path.bytesize > 4096

      path.freeze
    end

    def local_path(path)
      expanded = File.expand_path(local_name(path))
      raise ArgumentError, "image path exceeds 4096 bytes" if expanded.bytesize > 4096

      expanded.freeze
    end

    def enqueue_load(path)
      if path.is_a?(ImageAsset)
        Builder.new(Style.new).image_bytes(path.bytes)
        key = path.key
        enqueue(:load_bytes, key, path.bytes.unpack1("H*"))
        return key
      end

      # Reuse the same local-file and image-header checks as Builder#image.
      key = Builder.new(Style.new).image(local_path(path)).path
      enqueue(:load, key)
      key
    end

    def enqueue(op, path = nil, bytes = nil)
      waiting = pending
      raise RangeError, "too many pending image commands" if waiting.length >= 128

      @requests.value = waiting + [{ op:, path:, bytes:, revision: @requests.version + 1 }.compact]
      nil
    end

    def pending
      @requests.value.drop_while { |cmd| cmd.fetch(:revision) <= @acknowledged }
    end

    def instruction(owner)
      { owner:, revision: @requests.version, commands: pending }
    end

    def peek(path) = @latest&.entries&.[](path)

    def check_owner(owner)
      raise ArgumentError, "image store is mounted in another window" if @owner && !@owner.equal?(owner)
    end

    def attach(owner)
      check_owner(owner)
      @owner = owner
    end

    def detach(owner)
      return unless @owner.equal?(owner)

      @owner = @latest = nil
      @observed.value = [] unless @observed.value.empty?
    end

    def receive(revision, json, capacity)
      return false unless @requests.version == revision

      data = JSON.parse(json)
      entries = data["entries"] if data.is_a?(Hash)
      unless entries.is_a?(Array) && entries.size <= capacity && data["count"].is_a?(Integer) &&
             data["count"] == entries.length && data["empty"] == entries.empty?
        raise ArgumentError, "inconsistent native image count"
      end
      records = {}
      entries.each do |item|
        raise ArgumentError, "invalid image entry" unless item.is_a?(Hash) && item["path"].is_a?(String)

        path = cache_key(item["path"])
        raise ArgumentError, "invalid cache entry path" if path != item["path"] || records.key?(path)

        status = item["status"]
        error = item["error"]
        unless %w[loading ready failed].include?(status) &&
               (status == "failed" ? error.is_a?(String) && !error.empty? : error.nil?)
          raise ArgumentError, "invalid image entry state"
        end
        pixels = read_pixels(item["pixels"], status)
        records[path] = ImageEntry.new(path, status.to_sym, error&.freeze, pixels)
      end
      @acknowledged = revision
      value = ImageStoreSnapshot.new(data["count"], data["empty"], records.freeze)
      return false if @latest == value

      @latest = value
      @observed.value = [value]
      true
    rescue JSON::ParserError => error
      raise ArgumentError, "invalid image cache report: #{error.message}"
    end

    def read_pixels(data, status)
      return if data.nil?

      hex = data["bgra"] if data.is_a?(Hash)
      unless status == "ready" && hex.is_a?(String) && hex.bytesize.even? && hex.match?(/\A[0-9a-f]+\z/)
        raise ArgumentError, "invalid native BGRA payload"
      end
      CachePixels.new(width: data["width"], height: data["height"], bgra: [hex].pack("H*"))
    end
  end

  class Session
    class ImageStores
      Mount = Data.define(:owner, :store, :key, :generation, :capacity, :revision)

      def initialize
        @identity = Object.new
        @next_owner = 0
        @mounted = {}
        @by_owner = {}
        @views = {}
        @waiting = {}
      end

      def reset
        @next = {}
        @prior_views = @waiting.merge(@views).transform_keys(&:owner)
        @next_views = {}
      end

      # A root refresh precedes lazy measurement. Keep the previous mount
      # until the same viewport publishes its first actual batch.
      def viewport(view)
        empty = view.node.is_a?(VirtualList) && view.node.count.zero?
        @next_views[view] = empty ? {} : @prior_views.fetch(view.owner, {})
      end

      def nested(view, previous)
        prior = @waiting.delete(previous) || @views.delete(previous) || {}
        @waiting[view] = prior
        publish(view) if view.node.is_a?(VirtualList) && view.node.count.zero?
      end

      def retire(view)
        removed = @waiting.delete(view) || @views.delete(view)
        @released = true if removed && !removed.empty?
      end

      def collect(view)
        previous = @collecting
        @collecting = view.image_stores
        yield
      ensure
        @collecting = previous
      end

      # Only serialized batches own providers. A retired view cannot publish
      # into a new generation, even if its viewport identity was reused.
      def publish(view)
        view.commit
        old = @waiting.delete(view) || @views[view]
        return unless old

        @views[view] = view.image_stores.dup
        reconcile if @released || old != @views[view]
      end

      def provider(source)
        mount = (@collecting || @next)[source.store]
        if mount
          raise ArgumentError, "conflicting image providers" unless mount.key.equal?(source)

          return source.store.__send__(:instruction, mount.owner).merge(capacity: source.capacity)
        end
        register(source).merge(capacity: source.capacity)
      end

      def register(node)
        store = node.store
        target = @collecting || @next
        raise ArgumentError, "duplicate image store in window" if target.key?(store)

        store.__send__(:check_owner, @identity)
        old = @mounted[store]
        key = node.is_a?(ImageProvider) ? node : node.key
        owner = if old && old.key == key && old.generation == node.generation && old.capacity == node.capacity
                  old.owner
                else
                  @next_owner += 1
                end
        request = store.__send__(:instruction, owner)
        target[store] = Mount.new(owner, store, key, node.generation, node.capacity, request.fetch(:revision))
        request
      end

      def start
        @mounted.each_key { |store| store.__send__(:check_owner, @identity) }
        @mounted.each_key { |store| store.__send__(:attach, @identity) }
        @active = true
      end

      def finish
        @root = @next
        @views = {}
        @waiting = @next_views
        @prior_views = nil
        reconcile
      end

      private def reconcile
        @released = false
        mounted = @root.dup
        @views.each_value do |batch|
          batch.delete_if { |_, mount| mount.generation != mount.key.generation }
          mounted.merge!(batch) do |_, old, current|
            raise ArgumentError, "conflicting image providers" unless old.owner == current.owner

            old.revision > current.revision ? old : current
          end
        end
        # Confirmed consumers win over last frame's provisional references.
        # They can switch the provider for one store together on a refresh.
        @waiting.each_value do |batch|
          batch.delete_if do |store, mount|
            current = mounted[store]
            mount.generation != mount.key.generation || (current && current.owner != mount.owner)
          end
          batch.each { |store, mount| mounted[store] ||= mount }
        end
        if @active
          @mounted.each do |store, previous|
            store.__send__(:detach, @identity) unless mounted[store]&.owner == previous.owner
          end
          mounted.each_key { |store| store.__send__(:attach, @identity) }
        end
        @mounted = mounted
        @by_owner = @mounted.values.to_h { |mount| [mount.owner, mount] }
      end

      def close
        @mounted.each_key { |store| store.__send__(:detach, @identity) } if @active
        @active = false
        @mounted.clear
        @by_owner.clear
        @views.clear
        @waiting.clear
        @root = @next = @prior_views = @next_views = nil
      end

      def receive(owner, revision, json)
        mount = @by_owner[owner]
        return unless @active && mount && mount.revision == revision

        mount.store.__send__(:receive, revision, json, mount.capacity)
      end
    end
    private_constant :ImageStores

    def image_store_snapshot(owner, revision, json)
      return unless @image_stores.receive(owner, revision, json)

      interaction_update if @dirty
    end
  end

  def self.dispatch_image_store(route, owner, revision, json)
    @windows.fetch(route).image_store_snapshot(owner, revision, json)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_image_store
end
