# frozen_string_literal: true

module GPUI
  class ImageRegistry
    def initialize
      @loaders = {}
    end

    def register(extension, &loader)
      unless extension.is_a?(String) && extension.match?(/\A[a-zA-Z0-9][a-zA-Z0-9_-]*\z/) && loader
        raise ArgumentError, "expected image extension and loader"
      end
      key = extension.downcase
      raise ArgumentError, "duplicate image loader: #{key}" if @loaders.key?(key)

      @loaders[key] = loader
      self
    end

    def extensions
      (Image.extensions_for | @loaders.keys).freeze
    end

    def loader_for(path)
      @loaders[File.extname(path).delete_prefix(".").downcase]
    end
  end

  ImageStyle = Data.define(:fit, :grayscale, :loading, :fallback) do
    def initialize(fit: :contain, grayscale: false, loading: nil, fallback: nil)
      Image.validate_fit(fit)
      raise ArgumentError, "expected boolean grayscale" unless grayscale.equal?(true) || grayscale.equal?(false)

      super(fit:, grayscale:, loading: Image.status(loading), fallback: Image.status(fallback))
    end
  end

  module StyledImage
    def image_style
      ImageStyle.new(fit:, grayscale:, loading:, fallback:)
    end
  end

  ImageBytes = Data.define(:bytes, :style, :fit, :grayscale, :loading, :fallback, :cache) do
    include StyledImage
  end
  ImageStatus = Data.define(:layout)

  IMAGE_HEADERS = { tiff: ["II*\0".b, "MM\0*".b], ico: ["\0\0\x01\0".b], pnm: [/P[1-7][\t-\r ]/n] }.freeze
  private_constant :IMAGE_HEADERS

  Image = Data.define(:path, :style, :fit, :grayscale, :loading, :fallback, :cache, :failed) do
    include StyledImage

    def self.status(label)
      return label if label.nil? || label.is_a?(ImageStatus)

      text = label.dup.force_encoding("UTF-8") if label.is_a?(String)
      unless text && text.valid_encoding? && text.bytesize.between?(1, 512) && !text.strip.empty? && !text.include?("\0")
        raise ArgumentError, "expected nonempty image status text (up to 512 bytes)"
      end
      text.freeze
    end

    # The 0.3 built-in registry is static. Keep inspection independent of native loading.
    def self.extensions
      %w[avif jpg jpeg png gif webp tif tiff tga dds bmp ico hdr exr pbm pam ppm pgm ff farbfeld qoi svg].freeze
    end

    def self.extensions_for(decoder = :default)
      return decoder.extensions if decoder.is_a?(ImageRegistry)

      raise ArgumentError, "expected :default or ImageRegistry" unless decoder == :default

      return GPUI.native_image_extensions.freeze if GPUI.respond_to?(:native_image_extensions)

      extensions
    end

    def self.validate_fit(value)
      raise ArgumentError, "unknown object fit" unless %i[contain cover fill none scale_down].include?(value)

      value
    end
  end

  def self.encoded_image(bytes)
    raise TypeError, "expected encoded image String" unless bytes.is_a?(String)
    raise ArgumentError, "image bytes must be 1..4194304 bytes" unless bytes.bytesize.between?(1, 4_194_304)

    data = bytes.b.freeze
    unless data.start_with?("\x89PNG\r\n\x1A\n".b, "\xFF\xD8\xFF".b, "BM", *IMAGE_HEADERS.values.flatten) ||
           (data.start_with?("RIFF") && data[8, 4] == "WEBP") ||
           (data.bytesize >= 14 && data.start_with?("GIF87a", "GIF89a") &&
            data.unpack("@6v2").all?(&:positive?) && data.end_with?(";"))
      raise ArgumentError, "expected encoded PNG, JPEG, GIF, BMP, WebP, TIFF, ICO or PNM"
    end
    data
  end
  private_class_method :encoded_image

  class Builder
    def image(path, style: nil, cache: nil, registry: nil, image_style: ImageStyle.new, **options)
      raise TypeError, "expected ImageRegistry" unless registry.nil? || registry.is_a?(ImageRegistry)
      treatment = image_treatment(image_style, options)
      provider = defined?(ImageProvider) && cache.is_a?(ImageProvider)
      if provider
        path = cache.__send__(:source, path)
        return image_bytes(path.bytes, style:, cache:, image_style: treatment) if path.is_a?(ImageAsset)
      end
      raise TypeError, "expected String path" unless path.is_a?(String)
      if path.empty? || path.include?("\0") || path.match?(/\A[a-z][a-z0-9+.-]*:(?![\\\/])/i) || path.include?("://")
        raise ArgumentError, "expected local image path"
      end

      key = provider ? cache : (ImageCache.validate_key(cache) unless cache.nil?)
      path = File.expand_path(path).freeze
      if File.file?(path)
        if (loader = registry&.loader_for(path))
          raise ArgumentError, "encoded images cannot use a named file cache" if key && !provider

          bytes = loader.call(path)
          return image_bytes(bytes, style:, cache:, image_style: treatment) unless bytes.nil?
        elsif recognized_image?(path, treatment.fallback)
          return append(Image.new(path, Style.new.merge(style), *treatment.to_h.values, key, nil))
        end
      end
      raise ArgumentError, "expected local PNG, JPEG, GIF, BMP, WebP, TIFF, ICO or PNM" unless treatment.fallback

      append(Image.new(path, Style.new.merge(style), *treatment.to_h.values, provider ? cache : nil, true))
    end

    alias img image

    def image_bytes(bytes, style: nil, cache: nil, image_style: ImageStyle.new, **options)
      raise TypeError, "expected ImageProvider" unless cache.nil? || cache.is_a?(ImageProvider)
      data = GPUI.send(:encoded_image, bytes)

      treatment = image_treatment(image_style, options)
      append(ImageBytes.new(data, Style.new.merge(style), *treatment.to_h.values, cache))
    end

    def image_content(gap: 0, style: nil, &block)
      panel = Builder.layout(:column, gap, @button_style, Style.new.merge(style), &block)
      raise ArgumentError, "expected nonempty image content" if panel.children.empty?

      ImageStatus.new(panel)
    end

    def image_status(gap: 0, style: nil, &block)
      panel = Builder.layout(:column, gap, @button_style, Style.new.merge(style), &block)
      unless gap <= 255 && panel.children.size.between?(1, 4)
        raise ArgumentError, "expected 1..4 status lines with 0..255 gap"
      end
      lines = panel.children.map do |line|
        unless line.is_a?(Text) && !line.id && line.size <= 255
          raise ArgumentError, "expected static status text up to size 255"
        end
        line.with(content: Image.status(line.content))
      end
      ImageStatus.new(panel.with(children: lines.freeze))
    end

    private

    def image_treatment(base, options)
      raise TypeError, "expected ImageStyle" unless base.is_a?(ImageStyle)

      options.empty? ? base : ImageStyle.new(**base.to_h.merge(options))
    end

    def recognized_image?(path, fallback)
      header = File.binread(path, 13).to_s
      case File.extname(path).downcase
      when ".png" then header.start_with?("\x89PNG\r\n\x1A\n".b)
      when ".jpg", ".jpeg" then header.start_with?("\xFF\xD8\xFF".b)
      when ".bmp" then header.start_with?("BM")
      when ".webp" then header.start_with?("RIFF") && header[8, 4] == "WEBP"
      when ".gif"
        header.bytesize == 13 && %w[GIF87a GIF89a].include?(header[0, 6]) &&
          header.unpack("@6v2").all?(&:positive?) && File.binread(path, 1, File.size(path) - 1) == ";"
      when ".tif", ".tiff" then header.start_with?(*IMAGE_HEADERS[:tiff])
      when ".ico" then header.start_with?(*IMAGE_HEADERS[:ico])
      when ".pnm", ".pbm", ".pgm", ".ppm", ".pam" then header.start_with?(*IMAGE_HEADERS[:pnm])
      end
    rescue Errno::ENOENT, Errno::EACCES
      raise unless fallback

      false
    end
  end
end
