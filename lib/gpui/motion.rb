# frozen_string_literal: true

require_relative "motion_frame"

module GPUI
  UNARY_MOTION = lambda do |callback|
    Proc === callback && callback.arity == 1 && callback.parameters.none? { |kind, _| kind == :keyreq }
  end
  private_constant :UNARY_MOTION

  class Animation
    attr_reader :duration_ms, :easing, :playback, :max_fps, :steps

    NUMBER = lambda do |value, low, high|
      (value.is_a?(Integer) || value.is_a?(Float)) && value.between?(low, high)
    end
    private_constant :NUMBER

    def self.live_easing?(curve)
      UNARY_MOTION.call(curve)
    end

    def self.evaluate(curve, progress)
      raise ArgumentError, "expected a one-argument easing" unless live_easing?(curve)
      raise ArgumentError, "expected normalized progress" unless NUMBER.call(progress, 0, 1)

      value = curve.call(progress.to_f)
      raise ArgumentError, "expected an easing result in -4..4" unless NUMBER.call(value, -4, 4)

      value.to_f
    end

    def self.sample(count: 33)
      raise ArgumentError, "expected 2..257 samples" unless count.is_a?(Integer) && count.between?(2, 257)
      raise ArgumentError, "expected a sample block" unless block_given?

      Array.new(count) do |i|
        value = yield(i.fdiv(count - 1))
        raise ArgumentError, "expected a sample in -4..4" unless NUMBER.call(value, -4, 4)

        value
      end.freeze
    end

    def initialize(duration_ms:, easing: :linear, playback: :once, max_fps: nil, steps: nil)
      raise ArgumentError, "expected 1..60000 ms" unless duration_ms.is_a?(Integer) && duration_ms.between?(1, 60_000)
      raise ArgumentError, "unknown playback" unless %i[once repeat synced].include?(playback)
      raise ArgumentError, "expected 1..240 fps" unless max_fps.nil? || NUMBER.call(max_fps, 1, 240)
      raise ArgumentError, "expected 1..4096 steps" unless steps.nil? || (steps.is_a?(Integer) && steps.between?(1, 4096))
      raise ArgumentError, "steps replace the frame cap" if steps && max_fps

      if easing.is_a?(Array)
        unless easing.size.between?(2, 257) && easing.all? { |n| NUMBER.call(n, -4, 4) }
          raise ArgumentError, "expected 2..257 samples in -4..4"
        end
        easing = easing.dup.freeze
      elsif !%i[linear quadratic ease_in_out ease_out_quint heartbeat bounce pulsating].include?(easing) &&
            !Animation.live_easing?(easing)
        raise ArgumentError, "unknown easing"
      end
      @duration_ms, @easing, @playback, @max_fps, @steps = duration_ms, easing, playback, max_fps, steps
      freeze
    end

    def to_h
      { duration_ms:, easing:, playback:, max_fps:, steps: }
    end

    def repeat
      with(playback: :repeat)
    end

    def repeat_synced
      with(playback: :synced)
    end

    def with_easing(*curves, &block)
      curves << block if block
      raise ArgumentError, "expected one easing or a block" unless curves.length == 1

      with(easing: curves.first)
    end

    def with_max_fps(max_fps)
      with(max_fps:)
    end

    def with_steps(steps)
      with(steps:)
    end

    private def with(**changes)
      Animation.new(**to_h.merge(changes))
    end
  end

  SpringTiming = Data.define(:target, :initial, :stiffness, :damping, :mass, :epsilon, :playback)
  Motion = Data.define(:key, :plan, :frames, :map_element, :child, :render_frame)
  MotionElement = Data.define(:content, :segment, :progress, :position)

  # A slot exists only while constructing a mapped subtree. Record the insertion
  # point, not the original node, until we know the target belongs to the result.
  class MotionChild
    def initialize(content)
      @content = content
    end

    def content
      @content || raise("motion child expired")
    end

    def mount(builder)
      raise "motion child expired" unless @content
      raise TypeError, "expected a GPUI::Builder" unless builder.is_a?(Builder)
      raise ArgumentError, "motion child already mounted" if @target
      raise ArgumentError, "motion target expired" if builder.children.frozen?

      @target = builder.children
      @index = @target.size
      nil
    end

    def transform(button_style)
      body = Builder.new(button_style)
      yield self, body
      root = Layout.new(:column, 0, body.children.freeze, Style.new, nil)
      return content if @target.equal?(root.children) && root.children.empty?

      mapped = insert(root)
      raise ArgumentError, "mount inside the mapped layout or a non-clickable div" if @target && !@placed
      raise ArgumentError, "expected a mapped child or replacement" if mapped.children.empty?

      mapped
    ensure
      body.children.freeze
      @content = @target = nil
    end

    private def insert(node)
      raise ArgumentError, "use mount to retain the original child" if node.equal?(@content)
      return node unless node.is_a?(Layout) || (node.is_a?(Div) && !node.on_click)

      children = nil
      node.children.each_with_index do |child, index|
        mapped = insert(child)
        (children ||= node.children.dup)[index] = mapped unless mapped.equal?(child)
      end
      if node.children.equal?(@target)
        raise ArgumentError, "motion target repeated" if @placed

        @placed = true
        (children ||= node.children.dup).insert(@index, content)
      end
      children ? node.with(children: children.freeze) : node
    end
  end

  class MotionTransform
    def initialize(&mapper)
      unless mapper && mapper.arity == 2 && mapper.parameters.none? { |kind, _| kind == :keyreq }
        raise ArgumentError, "expected a child and builder block"
      end

      @mapper = mapper
      freeze
    end

    def apply(content, button_style)
      MotionChild.new(content).transform(button_style, &@mapper)
    end
  end

  def self.map_element(&mapper)
    MotionTransform.new(&mapper)
  end

  class Builder
    def with_animation(key:, animation:, from: nil, to: nil, map_element: nil, render_frame: nil, &block)
      raise TypeError, "expected GPUI::Animation" unless animation.instance_of?(Animation)
      if from.nil? && to.nil? && (render_frame || Proc === map_element)
        from = to = Style.new
      end
      raise ArgumentError, "expected both from and to" if from.nil? || to.nil?

      mapped_motion(key, animation, [from, to], map_element, render_frame, &block)
    end

    def with_animations(key:, animations:, frames: nil, map_element: nil, render_frame: nil, &block)
      unless animations.is_a?(Array) && animations.size.between?(1, 32)
        raise ArgumentError, "expected 1..32 animations"
      end
      frames = Array.new(animations.size + 1, Style.new) if frames.nil? && (render_frame || Proc === map_element)
      unless frames.is_a?(Array) && frames.size == animations.size + 1
        raise ArgumentError, "expected 1..32 animations and one more frame than animations"
      end
      animations.each_with_index do |animation, index|
        raise TypeError, "expected GPUI::Animation" unless animation.instance_of?(Animation)
        if animation.playback != :once && index < animations.size - 1
          raise ArgumentError, "only the last animation can repeat"
        end
      end
      mapped_motion(key, animations.dup.freeze, frames, map_element, render_frame, &block)
    end

    def with_spring(key:, frames: nil, target:, initial: nil, stiffness: 170, damping: 14, mass: 1,
                    epsilon: 0.001, playback: :running, map_element: nil, render_frame: nil, &block)
      frames = Array.new(2, Style.new) if frames.nil? && (render_frame || Proc === map_element)
      raise ArgumentError, "expected 2..33 frames" unless frames.is_a?(Array) && frames.size.between?(2, 33)
      raise ArgumentError, "unknown playback" unless %i[running paused stopped completed cancelled].include?(playback)

      plan = SpringTiming.new(transition_number(target, 0, frames.size - 1),
                              initial.nil? ? nil : transition_number(initial, 0, frames.size - 1),
                              transition_number(stiffness, 1, 2000), transition_number(damping, 0.1, 100),
                              transition_number(mass, 0.1, 10), transition_number(epsilon, 0.0001, 0.25), playback)
      mapped_motion(key, plan, frames, map_element, render_frame, &block)
    end

    private

    def mapped_motion(key, plan, frames, map_element, render_frame, &block)
      key = transition_key(key)
      unless map_element.nil? || map_element.is_a?(Style) || map_element.is_a?(MotionTransform) || UNARY_MOTION.call(map_element)
        raise TypeError, "expected GPUI::Style, GPUI.map_element or a one-argument mapper"
      end
      raise TypeError, "expected render_frame proc" unless render_frame.nil? || Proc === render_frame
      raise ArgumentError, "expected a layout block or render_frame" unless block || render_frame

      properties = nil
      frames.each do |frame|
        raise TypeError, "expected GPUI::Style keyframe" unless frame.is_a?(Style)

        values = frame.rgb_pixels
        raise ArgumentError, "keyframes need pixel sizes" if values.values_at(:width, :height).compact.grep_v(Numeric).any?

        keys = values.keys
        properties ||= keys
        unless keys == properties && (!keys.empty? || render_frame || Proc === map_element) &&
               (keys - %i[left top width height opacity radius padding padding_x padding_y border border_width background color]).empty?
          raise ArgumentError, "keyframes must share animatable properties or use a live map or renderer"
        end
      end
      frames = frames.dup.freeze
      child = Builder.layout(:column, 0, @button_style, Style.new, &(block || ->(_empty) {}))
      if map_element.is_a?(MotionTransform)
        child = map_element.apply(child, @button_style)
        map_element = nil
      end
      append(Motion.new(key, plan, frames, map_element, child, render_frame))
    end
  end

  class Session
    private def encode_timing(timing, segment)
      wire = timing.to_h.compact
      wire[:easing] = register_motion_easing(timing.easing, segment) if Proc === timing.easing
      wire
    end

    private def encode_motion(node)
      plan = case node.plan
             when Animation then { kind: :single, animation: encode_timing(node.plan, 0) }
             when Array then { kind: :sequence, animations: node.plan.each_with_index.map { |a, i| encode_timing(a, i) } }
             when SpringTiming then node.plan.to_h.compact.merge(kind: :spring)
             else raise TypeError, "unknown motion plan"
             end
      wire = { kind: :transition, effect: :mapped, key: node.key, plan:, frames: node.frames.map(&:pixels),
               child: encode(node.child) }
      frame = live_motion_frame(node) if node.render_frame
      if Proc === node.map_element
        wire[:map_frame] = register_paint(LiveMap.new(node, frame&.view))
      elsif node.map_element
        wire[:map_element] = node.map_element.pixels
      end
      wire[:render_frame] = register_paint(frame) if frame
      wire
    end
  end
end
