# frozen_string_literal: true

require "minitest/autorun"
require "gpui"
require "timeout"

class TasksTest < Minitest::Test
  def setup
    @now = 0.0
    @tasks = GPUI::Tasks.new(clock: -> { @now })
  end

  def teardown
    @tasks&.close
  end

  def test_timers_skip_missed_intervals_and_defer_nested_scheduling
    ran = []
    @tasks.after(0.5) { ran << :once; @tasks.after(0) { ran << :nested } }
    repeat = @tasks.every(1) { ran << :repeat }
    refute @tasks.poll
    @now = 3
    assert @tasks.poll
    assert_equal %i[once repeat], ran
    assert @tasks.poll
    refute @tasks.poll
    @now = 4
    @tasks.poll
    repeat.cancel
    @now = 9
    refute @tasks.poll
    assert_equal %i[once repeat nested repeat], ran
  end

  def test_worker_and_callbacks_run_on_expected_threads
    results = []
    @tasks.async { Thread.current }.on_success { |value| results << [value, Thread.current] }
    Timeout.timeout(3) { Thread.pass until @tasks.poll }
    refute_equal Thread.current, results.first.first
    assert_equal Thread.current, results.first.last
    refute @tasks.poll
    errors = []
    error = IOError.new("bad read")
    @tasks.async { raise error }.on_success { flunk }.on_error { |e| errors << e }
    Timeout.timeout(3) { Thread.pass until @tasks.poll }
    assert_same error, errors.first
    @tasks.async { raise error }.on_success { flunk }
    got = assert_raises(IOError) { Timeout.timeout(3) { Thread.pass until @tasks.poll } }
    assert_same error, got
  end

  def test_cancel_and_close_suppress_callbacks
    job = @tasks.after(0) { flunk }
    job.cancel
    assert job.cancelled?
    refute @tasks.poll
    gate = Queue.new
    done = Queue.new
    work = @tasks.async { gate.pop; done << true }.on_success { flunk }
    @tasks.poll
    @tasks.close
    gate << true
    Timeout.timeout(2) { done.pop }
    assert work.cancelled?
    refute @tasks.poll
    assert_raises(RuntimeError) { @tasks.after(1) {} }
  end

  def test_reject_unsafe_arguments
    assert_raises(ArgumentError) { @tasks.every(0) {} }
    assert_raises(ArgumentError) { @tasks.after(-1) {} }
    assert_raises(ArgumentError) { @tasks.after(Float::NAN) {} }
    assert_raises(ArgumentError) { @tasks.after(0) }
    assert_raises(ArgumentError) { @tasks.async }
    assert_raises(RuntimeError) { GPUI.tasks }
    assert_instance_of ThreadError, Thread.new { @tasks.after(1) {} rescue $! }.value
  end

  def test_abrupt_worker_exit_uses_the_error_channel
    errors = []
    @tasks.async { Thread.exit }.on_error { |error| errors << error }
    Timeout.timeout(3) { Thread.pass until @tasks.poll }
    assert_instance_of ThreadError, errors.fetch(0)
    refute @tasks.busy?
  end

  def test_input_subscribers_schedule_in_the_owning_window
    name = GPUI.state("Ada")
    updates = []
    name.subscribe { GPUI.tasks.after(0) { updates << name.value } }
    app = GPUI::Windows.new
    app.window { |ui| ui.input(name) }
    app.frames
    app.open(9, 0)
    app.fetch(9).edit(name.object_id, "Jo")
    assert app.busy?
    app.poll
    assert_equal ["Jo"], updates
    refute app.busy?
    assert_raises(RuntimeError) { GPUI.tasks }
  ensure
    app.shutdown
  end

  def test_window_scoping_changes_and_no_headless_side_effects
    app = GPUI::Windows.new
    value = GPUI.state(0)
    total = GPUI.computed { value.value * 2 }
    ticks = []
    app.window(on_open: -> { GPUI.tasks.after(0) { ticks << :opened; value.value += 1 } }) do |ui|
      ui.text(total.value.to_s)
      ui.button("later") { GPUI.tasks.after(0) { value.value += 1 } }
    end
    app.window { |ui| ui.text(value.value.to_s) }
    app.frames
    assert_empty ticks
    app.open(1, 0)
    app.open(2, 1)
    changes = app.poll.to_h
    assert_equal [:opened], ticks
    assert_equal "2", JSON.parse(changes.fetch(1)).dig("patch", 0, 1, "content")
    assert_equal "1", JSON.parse(changes.fetch(2)).dig("patch", 0, 1, "content")
    assert_empty app.poll
    app.fetch(1).update(0)
    app.close(1)
    assert_empty app.poll
    assert_equal 1, value.value
    app.close(2)
    assert_raises(RuntimeError) { GPUI.tasks }
  end
end

class TaskWakeTest < Minitest::Test
  def test_change_during_render_is_not_lost
    count = GPUI.state(0)
    session = GPUI::Session.new do |ui|
      ui.text(count.value.to_s)
      Thread.new { count.value = 5 }.join if count.value == 1
    end
    session.snapshot
    session.start
    count.value = 1
    assert_equal "1", JSON.parse(session.poll).dig("patch", 0, 1, "content")
    assert session.busy?
    assert_equal "5", JSON.parse(session.poll).dig("patch", 0, 1, "content")
    refute session.busy?
  ensure
    session.close
  end

  def test_lazy_virtual_rows_subscribe_without_eager_reads_and_unsubscribe
    status = GPUI.state("old")
    visible = GPUI.state(true)
    calls = []
    model = GPUI::TableModel.new(["Value"], count: 100_000) do |i|
      calls << i
      [status.value]
    end
    session = GPUI::Session.new { |ui| ui.virtual_table(model, height: 100) if visible.value }
    session.snapshot
    session.start
    assert_empty calls
    assert_equal [["old"]], session.rows(0, 7, 8)
    status.value = "new"
    assert session.busy?
    assert_equal [], JSON.parse(session.poll).fetch("patch")
    assert_equal [["new"]], session.rows(0, 7, 8)
    assert_equal [7, 7], calls
    visible.value = false
    session.poll
    status.value = "hidden"
    refute session.busy?
  ensure
    session.close
  end

  def test_draining_jobs_returns_to_idle_and_ignores_closed_windows
    app = GPUI::Windows.new
    app.window { |ui| ui.button("Later") { GPUI.tasks.after(0) {} } }
    app.frames
    app.open(7, 0)
    refute app.busy?
    app.fetch(7).update(0)
    assert app.busy?
    app.poll
    refute app.busy?
    app.fetch(7).update(0)
    app.shutdown
    refute app.busy?
  end

  def test_worker_cannot_write_observed_state_directly
    tasks = GPUI::Tasks.new
    state = GPUI.state(0)
    tasks.async { state.value = 1 }.on_success { flunk }
    assert_raises(ThreadError) { Timeout.timeout(3) { Thread.pass until tasks.poll } }
    assert_equal 0, state.value
  ensure
    tasks.close
  end
end
