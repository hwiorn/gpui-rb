# frozen_string_literal: true

module GPUI
  class Task
    def initialize
      @cancelled = false
    end

    def cancel
      @cancelled = true
    end

    def cancelled?
      @cancelled
    end
  end

  class Work < Task
    def on_success(&callback)
      raise ArgumentError, "missing success handler" unless callback

      @success = callback
      self
    end

    def on_error(&callback)
      raise ArgumentError, "missing error handler" unless callback

      @error = callback
      self
    end

    def deliver(kind, result)
      case kind
      when :ok then @success&.call(result)
      when :error
        raise result unless @error
        @error.call(result)
      else raise ThreadError, "worker terminated without a result"
      end
    end
  end

  class Tasks
    MAX_WORKERS = 4
    Timer = Struct.new(:deadline, :period, :callback, :animated_state)
    private_constant :Timer

    def initialize(clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @clock = clock
      @owner = Thread.current
      @timers = {}
      @workers = {}
      @closed = false
    end

    def after(seconds, &callback)
      timer(seconds, false, callback)
    end

    def every(seconds, &callback)
      timer(seconds, true, callback)
    end

    def animate(state, to:, duration:, easing: :linear)
      check_owner
      raise TypeError, "expected GPUI::State" unless state.is_a?(State)

      from = state.value
      unless (from.is_a?(Integer) || from.is_a?(Float)) && to.instance_of?(from.class)
        raise TypeError, "expected matching Integer or Float endpoints"
      end
      raise ArgumentError, "non-finite endpoint" unless from.finite? && to.finite?
      unless (duration.is_a?(Integer) || duration.is_a?(Float)) && duration.positive? && duration.to_f.finite?
        raise ArgumentError, "expected positive finite duration in seconds"
      end
      raise ArgumentError, "unknown easing" unless %i[linear ease_in ease_out ease_in_out].include?(easing)

      @timers.delete_if do |task, timer|
        next false unless timer.animated_state.equal?(state)

        task.cancel
        true
      end
      started = @clock.call
      task = Task.new
      tick = lambda do |now|
        elapsed = now - started
        if elapsed >= duration
          @timers.delete(task)
          state.value = to
        else
          fraction = ease(elapsed.to_r / duration.to_r, easing)
          value = from.to_r + (to.to_r - from.to_r) * fraction
          next_value = from.is_a?(Integer) ? value.round : value.to_f
          state.value = next_value unless state.value == next_value
        end
      end
      @timers[task] = Timer.new(started, 0, tick, state)
      task
    end

    def async(&work)
      check_owner
      raise ArgumentError, "missing work block" unless work
      raise ThreadError, "at most #{MAX_WORKERS} workers per window" if @workers.length >= MAX_WORKERS

      task = Work.new
      @workers[task] = Thread.new do
        Thread.current.thread_variable_set(:gpui_worker, true)
        [:ok, work.call]
      rescue Exception => error # Re-raise on the UI thread rather than losing the worker backtrace.
        [:error, error]
      end
      task
    end

    def busy?
      !@timers.empty? || !@workers.empty?
    end

    def close
      @closed = true
      [@timers, @workers].each do |entries|
        entries.each_key(&:cancel)
        entries.clear
      end
    end

    def poll
      return false if @closed || (@timers.empty? && @workers.empty?)

      check_owner
      now = @clock.call
      ran = false
      Thread.pass unless @workers.empty?
      @workers.keys.each do |task|
        worker = @workers[task]
        next if !worker || worker.alive?

        @workers.delete(task)
        next if task.cancelled?

        outcome = worker.value || [:error, ThreadError.new("worker terminated without a result")]
        task.deliver(*outcome)
        ran = true
      end
      @timers.keys.each do |task|
        timer = @timers[task]
        next unless timer
        if task.cancelled?
          @timers.delete(task)
          next
        end
        next if timer.deadline > now

        if timer.period
          timer.deadline = now + timer.period
        else
          @timers.delete(task)
        end
        timer.animated_state ? timer.callback.call(now) : timer.callback.call
        ran = true
      end
      ran
    end

    private

    def ease(t, curve)
      case curve
      when :linear then t
      when :ease_in then t * t
      when :ease_out then t * (2 - t)
      when :ease_in_out then t < 0.5 ? 2 * t * t : 1 - 2 * (1 - t)**2
      end
    end

    def check_owner
      raise ThreadError, "schedule work from the owning thread" unless Thread.current == @owner
      raise "window closed" if @closed
    end

    def timer(seconds, repeat, callback)
      check_owner
      raise ArgumentError, "missing timer block" unless callback
      raise TypeError, "expected seconds as Integer or Float" unless seconds.is_a?(Integer) || seconds.is_a?(Float)
      unless seconds.to_f.finite? && (repeat ? seconds.positive? : seconds >= 0)
        raise ArgumentError, "invalid timer delay"
      end

      task = Task.new
      @timers[task] = Timer.new(@clock.call + seconds, repeat ? seconds : nil, callback)
      task
    end
  end

  def self.tasks
    Thread.current[:gpui_tasks] || raise("schedule work inside on_open or a window callback")
  end
end
