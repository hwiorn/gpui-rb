# frozen_string_literal: true

require "rexml/document"

module GPUI
  Svg = Data.define(:source, :style, :tint, :rotation, :transform)
  class Builder
    def svg(path, assets: nil, **options)
      unless assets.nil?
        raise TypeError, "expected an ImageProvider" unless assets.is_a?(ImageProvider)

        assets.generation
        resolved = assets.resolve(path)
        return svg_data(resolved.bytes, **options) if resolved.is_a?(ImageAsset)

        path = resolved
      end
      raise TypeError, "expected String path" unless path.is_a?(String)
      raise ArgumentError, "expected local SVG" unless File.extname(path).downcase == ".svg" && File.file?(path)

      svg_data(File.binread(path, 262_145), **options)
    end

    alias vector_image svg

    def svg_data(source, tint: nil, rotation: nil, style: nil, scale: nil, translate: nil, alpha: nil, duration_ms: nil,
                 from: nil, spin: nil, alternate: nil, max_fps: nil, easing: nil, scale_easing: nil,
                 translation_easing: nil, rotation_easing: nil, alpha_easing: nil)
      raise TypeError, "expected SVG String" unless source.is_a?(String)
      unless tint.nil? || (tint.is_a?(String) && /\A#[0-9a-fA-F]{6}\z/.match?(tint))
        raise ArgumentError, "expected #RRGGBB tint"
      end
      target = SvgSource.pose(scale:, translate:, alpha:, rotation:)
      curves = { easing:, scale_easing:, translation_easing:, rotation_easing:, alpha_easing: }.compact
      timing = { spin:, alternate:, max_fps:, from: }.compact.merge(curves)
      transform = nil
      if duration_ms.nil?
        raise ArgumentError, "timed SVG options require duration_ms" unless timing.empty?

        transform = target if [scale, translate, alpha].any? { |n| !n.nil? }
      else
        raise ArgumentError, "expected duration_ms in 1..60000" unless duration_ms.is_a?(Integer) && duration_ms.between?(1, 60_000)
        raise ArgumentError, "expected max_fps in 1..240" unless max_fps.nil? || (max_fps.is_a?(Integer) && max_fps.between?(1, 240))
        unless [alternate, spin].compact.all? { |v| v.equal?(true) || v.equal?(false) }
          raise ArgumentError, "expected boolean spin and alternate"
        end
        unless curves.values.all? { |v| %i[linear quadratic ease_in_out ease_out_quint heartbeat].include?(v) || Animation.live_easing?(v) }
          raise ArgumentError, "unsupported SVG easing"
        end
        unless from.nil? || (from.is_a?(Hash) && !from.value?(nil))
          raise ArgumentError, "expected SVG starting pose"
        end
        if spin && [rotation, scale, translate, alpha].any? { |v| !v.nil? }
          raise ArgumentError, "spin derives its end from the initial pose"
        end
        timing[:from] = SvgSource.pose(**from).merge(rotation: from.fetch(:rotation, 0)).freeze if from
        transform = target.merge(timing, duration_ms:, alternate: alternate.nil? ? !spin : alternate).freeze
      end
      parsed = SvgSource.parse(source.dup.force_encoding("UTF-8"))
      append(Svg.new(parsed, Style.new.merge(style), tint&.delete_prefix("#")&.hex, rotation, transform))
    end
  end

  class Session
    private def encode_svg(node)
      image = node.to_h.compact.merge(kind: :svg, style: node.style.pixels)
      return image unless node.transform&.values&.any? { |value| Proc === value }

      timing = node.transform.transform_values { |value| Proc === value ? register_motion_easing(value) : value }
      # Stable identity is separate from the per-render callback generation.
      timing[:live_id] = @lazy_visuals ? lazy_visual_id(:svg) : (@svg_id += 1)
      image.merge(transform: timing)
    end
  end

  module SvgSource
    module_function

    def pose(scale: nil, translate: nil, alpha: nil, rotation: nil)
      pair = lambda do |value, bounds|
        unless value.is_a?(Array) && value.length == 2 &&
               value.all? { |n| (n.is_a?(Integer) || n.is_a?(Float)) && bounds.cover?(n) }
          raise ArgumentError, "expected a finite pair within #{bounds}"
        end
        value.dup.freeze
      end
      unless alpha.nil? || ((alpha.is_a?(Integer) || alpha.is_a?(Float)) && alpha.between?(0, 1))
        raise ArgumentError, "expected alpha in 0..1"
      end
      unless rotation.nil? || ((rotation.is_a?(Integer) || rotation.is_a?(Float)) && rotation.between?(-360, 360))
        raise ArgumentError, "expected rotation in degrees (-360..360)"
      end
      { scale: pair.call(scale.nil? ? [1, 1] : scale, 0.01..64),
        translate: pair.call(translate.nil? ? [0, 0] : translate, -65535..65535),
        alpha: alpha || 1 }.freeze
    end

    KEPT = 64
    private_constant :KEPT

    # The checked source and its width divided by its height. Canvases draw again and again, so keep recent results.
    def measure(source)
      @measured ||= {}
      found = @measured.delete(source) || begin
        parsed = parse(source.dup.force_encoding("UTF-8"))
        root = REXML::Document.new(parsed).root
        size = %w[width height].map { |name| root.attributes[name]&.delete_suffix("px") }
        size = root.attributes["viewBox"].strip.split(/[\s,]+/).last(2) unless size.all?
        width, height = size.map { |value| Float(value) }
        [parsed, width / height].freeze
      end
      @measured.shift if @measured.size >= KEPT
      @measured[source.dup.freeze] = found
    end

    def parse(source)
      raise ArgumentError, "invalid SVG bytes" unless source.valid_encoding? && source.bytesize <= 262_144

      source.sub!(/\A\uFEFF?<\?xml\s+version=(["'])1\.0\1(?:\s+encoding=(["'])utf-8\2)?\s*\?>\s*/i, "")
      if source.match?(/<!|<\?|&|\\|url\s*\(/i)
        raise ArgumentError, "unsupported SVG resource or declaration"
      end

      root = REXML::Document.new(source).root
      raise ArgumentError, "missing svg root" unless root&.expanded_name == "svg"

      if (box = root.attributes["viewBox"])
        coords = box.split(/[\s,]+/).map { |v| Float(v, exception: false) }
        unless coords.size == 4 && coords.all? { |v| v&.finite? } && coords.last(2).all? { |v| v.positive? && v <= 2048 }
          raise ArgumentError, "invalid SVG viewBox"
        end
      end
      dimensions = %w[width height].count { |attr| root.attributes[attr] }
      raise ArgumentError, "expected width and height or viewBox" unless dimensions == 2 || (dimensions.zero? && box)

      validate_svg(root, 0)
      source.freeze
    rescue REXML::ParseException
      raise ArgumentError, "invalid SVG"
    end

    def validate_svg(node, depth)
      allowed = %w[g path rect circle ellipse line polyline polygon]
      raise ArgumentError, "unsupported SVG element" unless depth.zero? || (depth < 32 && allowed.include?(node.expanded_name))

      attributes = %w[xmlns viewBox width height x y x1 y1 x2 y2 cx cy r rx ry points d fill stroke
                      stroke-width stroke-linecap stroke-linejoin opacity fill-rule transform]
      node.attributes.each_attribute do |attr|
        raise ArgumentError, "unsupported SVG attribute" unless attributes.include?(attr.expanded_name)
        if depth.zero? && %w[width height].include?(attr.name)
          value = Float(attr.value.delete_suffix("px"), exception: false)
          raise ArgumentError, "invalid SVG size" unless value && value.positive? && value <= 2048
        end
      end
      node.elements.each { |child| validate_svg(child, depth + 1) }
    end
  end
end
