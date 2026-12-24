# frozen_string_literal: true

module GPUI
  class Navigation
    def initialize(initial, routes:)
      unless routes.is_a?(Array) && routes.all?(Symbol) && routes.uniq.size == routes.size && routes.include?(initial)
        raise ArgumentError, "expected unique symbol routes including the initial route"
      end

      @routes = routes.dup.freeze
      @history = [initial]
      @index = 0
      @revision = GPUI.state(0)
    end

    def revision
      @revision.value
    end

    def current
      revision
      @history.fetch(@index)
    end

    def back?
      revision
      @index.positive?
    end

    def forward?
      revision
      @index + 1 < @history.size
    end

    def push(route, revision: self.revision)
      raise ArgumentError, "unknown route" unless @routes.include?(route)
      return false unless revision == self.revision && route != current

      move(@index + 1, @history.take(@index + 1) << route)
    end

    def back(revision: self.revision)
      revision == self.revision && back? && move(@index - 1)
    end

    def forward(revision: self.revision)
      revision == self.revision && forward? && move(@index + 1)
    end

    def reset(revision: self.revision)
      return false unless revision == self.revision && @history.size > 1

      move(0, [@history.first])
    end

    private

    def move(index, history = @history)
      # Guard the write before changing history, and notify only after both agree.
      GPUI.batch do
        @revision.value += 1
        @history = history
        @index = index
      end
      true
    end
  end
end
