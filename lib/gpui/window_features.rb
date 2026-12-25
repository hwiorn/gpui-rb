# frozen_string_literal: true

module GPUI
  class WindowFeatures
    ANCHORS = %i[top_left top_center top_right left_center center right_center
                 bottom_left bottom_center bottom_right].freeze
    EDGES = %i[top right bottom left].freeze
    private_constant :ANCHORS, :EDGES

    def self.native_views?
      RUBY_PLATFORM.include?("darwin") && !defined?(GPUI::TEST_PLATFORM)
    end

    def self.layer_shell?
      RUBY_PLATFORM.include?("linux") && !ENV["WAYLAND_DISPLAY"].to_s.empty? && !defined?(GPUI::TEST_PLATFORM)
    end

    def self.temporary_hide?
      RUBY_PLATFORM.include?("darwin") && !defined?(GPUI::TEST_PLATFORM)
    end

    def initialize(kind: :normal, titlebar: :standard, background: :opaque, decorations: nil,
                   position: nil, anchor: nil, offset: nil, display: nil, min_size: nil,
                   movable: true, minimizable: true, focus: true, show: true, titlebar_drag: false, tab_group: nil,
                   maximized: false, display_p3: false, traffic_lights: nil, frame_rates: nil, layer_shell: nil, icon: nil)
      raise ArgumentError, "unknown window kind" unless %i[normal popup floating dialog layer_shell].include?(kind)
      raise ArgumentError, "unknown titlebar" unless %i[standard hidden transparent].include?(titlebar)
      raise ArgumentError, "unknown window background" unless %i[opaque transparent blurred].include?(background)
      raise ArgumentError, "unknown decorations" unless decorations.nil? || %i[client server].include?(decorations)
      raise ArgumentError, "unknown window anchor" unless anchor.nil? || ANCHORS.include?(anchor)
      raise ArgumentError, "choose position or anchor" if !position.nil? && anchor
      raise ArgumentError, "offset needs an anchor" if !offset.nil? && !anchor
      unless display.nil?
        if display.is_a?(String)
          raise ArgumentError, "expected a display uuid" unless /\A\h{8}(?:-\h{4}){3}-\h{12}\z/.match?(display)

          display = display.downcase.freeze
        else
          raise TypeError, "expected a display index or uuid" unless display.is_a?(Integer)
          raise ArgumentError, "display index must be 0..65535" unless display.between?(0, 65_535)
        end
      end
      unless [movable, minimizable, focus, show, titlebar_drag, maximized, display_p3].all? { |v| v.equal?(true) || v.equal?(false) }
        raise TypeError, "expected boolean window flags"
      end
      if !show && (kind != :normal || !focus)
        raise ArgumentError, "show: false requires a focusable normal window"
      end

      unless tab_group.nil?
        raise TypeError, "expected String tab group" unless tab_group.is_a?(String)
        if tab_group.empty? || !tab_group.valid_encoding? || tab_group.include?("\0")
          raise ArgumentError, "invalid tab group"
        end
        tab_group = tab_group.dup.freeze
      end

      unless traffic_lights.nil?
        raise ArgumentError, "traffic_lights needs a titlebar" if titlebar == :hidden
        traffic_lights = pair(traffic_lights, 0..65_535)
      end
      frame_rates = rates(frame_rates) unless frame_rates.nil?
      unless layer_shell.nil?
        raise ArgumentError, "layer_shell options need kind: :layer_shell" unless kind == :layer_shell

        layer_shell = shell(layer_shell)
      end
      icon = GPUI.send(:encoded_image, icon).unpack1("H*").freeze unless icon.nil?
      position = pair(position) unless position.nil?
      offset = pair(offset) unless offset.nil?
      min_size = pair(min_size, 1..65_535) unless min_size.nil?
      @values = { kind:, titlebar:, background:, decorations:, position:, anchor:, offset:, display:,
                  min_size:, movable:, minimizable:, focus:, show:, titlebar_drag:, tab_group:,
                  maximized: maximized || nil, display_p3: display_p3 || nil, traffic_lights:, frame_rates:,
                  layer_shell:, icon: }.compact.freeze
      freeze
    end

    def to_h = @values

    def self.encode(features, size)
      raise TypeError, "expected GPUI::WindowFeatures" unless features.is_a?(WindowFeatures)

      values = features.to_h
      if size.nil? && (values[:position] || values[:anchor])
        raise ArgumentError, "position and anchor require an explicit window size"
      end
      values
    end

    private

    SHELL = {
      layer: ->(value) { %i[background bottom top overlay].include?(value) },
      edges: ->(value) { value.is_a?(Array) && value.any? && value.uniq == value && (value - EDGES).empty? },
      margin: ->(value) { value.is_a?(Array) && value.length == 4 && value.all? { |side| side.is_a?(Integer) && side.between?(-65_535, 65_535) } },
      reserve: ->(value) { value.is_a?(Integer) && value.between?(-1, 65_535) },
      reserve_edge: ->(value) { EDGES.include?(value) },
      keyboard: ->(value) { %i[none exclusive on_demand].include?(value) },
      namespace: ->(value) { value.is_a?(String) && value.valid_encoding? && !value.empty? && !value.include?("\0") }
    }.freeze
    private_constant :SHELL

    def shell(options)
      raise TypeError, "expected layer_shell options" unless options.is_a?(Hash)
      raise ArgumentError, "expected layer_shell options" if options.empty?

      options.each do |key, value|
        raise ArgumentError, "unknown or invalid layer_shell option: #{key}" unless SHELL[key]&.call(value)
      end
      edge = options[:reserve_edge]
      raise ArgumentError, "reserve_edge must be one of the edges" if edge && !options[:edges]&.include?(edge)

      options.transform_values { |value| value.is_a?(Symbol) || value.is_a?(Integer) ? value : value.dup.freeze }.freeze
    end

    # Frames per second. Zero stands for the display's own rate.
    def rates(value)
      raise TypeError, "expected frame rates" unless value.is_a?(Hash)
      unless !value.empty? && (value.keys - %i[inactive low_power thermal]).empty? &&
             value.values.all? { |rate| rate == :display || (rate.is_a?(Integer) && rate.between?(1, 1000)) }
        raise ArgumentError, "expected inactive, low_power or thermal rates of 1..1000 or :display"
      end

      value.transform_values { |rate| rate == :display ? 0 : rate }.freeze
    end

    def pair(value, range = -16_777_216..16_777_216)
      unless value.is_a?(Array) && value.size == 2 && value.all?(Integer)
        raise TypeError, "expected two integer pixels"
      end
      raise ArgumentError, "pixels outside #{range}" unless value.all? { |number| range.cover?(number) }

      value.dup.freeze
    end
  end

  Embedded = Data.define(:content_type, :content, :width, :height)

  class Builder
    def native_view(content_type, content, width:, height:)
      raise ArgumentError, "expected :web or :text" unless %i[web text].include?(content_type)
      raise TypeError, "expected plain text" unless content.is_a?(String)
      raise TypeError, "expected integer width and height" unless width.is_a?(Integer) && height.is_a?(Integer)
      unless width.between?(1, 65_535) && height.between?(1, 65_535)
        raise ArgumentError, "view dimensions must be in 1..65535"
      end
      raise ArgumentError, "embedded content exceeds 65536 bytes" if content.bytesize > 65_536

      text = content.dup.force_encoding(Encoding::UTF_8).freeze
      raise ArgumentError, "expected UTF-8 without NUL" unless text.valid_encoding? && !text.include?("\0")

      append(Embedded.new(content_type, text, width, height))
    end
  end
end
