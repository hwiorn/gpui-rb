require "minitest/autorun"
require "gpui"

class ReadConsistencyTest < Minitest::Test
  def test_repeated_read_does_not_cache_a_mixed_version
    state = GPUI.state(1)
    computed = GPUI.computed do
      before = state.value
      Thread.new { state.value = 2 }.join if before == 1
      [before, state.value]
    end
    assert_equal [1, 2], computed.value
    assert_equal [2, 2], computed.value
  end

  def test_initial_render_keeps_earliest_version_across_nested_computation
    state = GPUI.state("A")
    nested = GPUI.computed { state.value }
    session = GPUI::Session.new do |ui|
      first = state.value
      ui.text(first)
      Thread.new { state.value = "B" }.join if first == "A"
      ui.text(nested.value)
    end
    assert_equal %w[A B], JSON.parse(session.snapshot).fetch("children").map { |child| child["content"] }
    session.start
    assert session.busy?
    assert_equal "B", JSON.parse(session.poll).dig("patch", 0, 1, "content")
    refute session.busy?
  ensure
    session.close
  end

  def test_registration_rechecks_the_version_after_installing_the_listener
    state = GPUI.state("before")
    def state.subscribe(&listener)
      self.value = "after"
      super(&listener)
    end
    session = GPUI::Session.new { |ui| ui.text(state.value) }
    session.snapshot
    session.start
    assert session.busy?
    assert_equal "after", JSON.parse(session.poll).dig("patch", 0, 1, "content")
  ensure
    session.close
  end
end

class ReactiveTest < Minitest::Test
  def test_cache_and_conditional_dependencies
    choose = GPUI.state(true)
    left = GPUI.state(1)
    right = GPUI.state(2)
    calls = 0
    selected = GPUI.computed { choose.value ? left.value : right.value }
    doubled = GPUI.computed { calls += 1; selected.value * 2 }
    assert_equal 2, doubled.value
    right.value = 3
    assert_equal 2, doubled.value
    assert_equal 1, calls
    choose.value = false
    assert_equal 6, doubled.value
    left.value = 5
    assert_equal 6, doubled.value
    assert_equal 2, calls
  end

  def test_batch_and_unsubscribe
    state = GPUI.state(0)
    changes = []
    stop = state.subscribe { |v| changes << v }
    GPUI.batch do
      state.value = 1
      GPUI.batch { state.value = 2 }
      assert_equal 2, state.value
      assert_empty changes
    end
    assert_equal [2], changes
    stop.call
    state.value = 3
    assert_equal [2], changes
  end

  def test_cycle_does_not_poison_tracker
    cycle = nil
    cycle = GPUI.computed { cycle.value }
    assert_raises(RuntimeError) { cycle.value }
    assert_equal 1, GPUI.computed { 1 }.value
  end

  def test_component_instance_survives_rebuilds
    klass = Class.new(GPUI::Component) do
      def initialize
        @count = GPUI.state(0)
      end

      def render(ui)
        ui.button(@count.value.to_s) { @count.value += 1 }
      end
    end
    counter = klass.new
    build = -> { GPUI.build { |ui| ui.component(counter) }.children.first }
    build.call.click
    assert_equal "1", build.call.label
    assert_raises(TypeError) { GPUI.build { |ui| ui.component(123) } }
  end
end

class CollectionStateTest < Minitest::Test
  def test_nested_mutation_cannot_bypass_invalidation
    original = { "items" => [1] }
    state = GPUI.state(original)
    size = GPUI.computed { state.value.fetch("items").size }
    assert_equal 1, size.value
    original["items"] << 2
    assert_equal [1], state.value["items"]
    assert_raises(FrozenError) { state.value["items"] << 2 }
    state.value = original
    assert_equal 2, size.value
  end
end

class MemoizedTest < Minitest::Test
  def test_related_state_style_and_callback
    count = GPUI.state(0)
    other = GPUI.state(1)
    calls = 0
    counter = Class.new(GPUI::Component) do
      define_method(:render) do |ui|
        calls += 1
        ui.button(count.value.to_s) { count.value += 1 }
      end
    end.new
    render = lambda do |**options|
      GPUI.build(**options) do |ui|
        ui.text(other.value.to_s)
        assert_same counter, ui.memoized(counter)
      end.children.last
    end
    first = render.call
    other.value = 2
    assert_same first, render.call
    first.click
    assert_equal "1", render.call.label
    assert_equal 2, calls
    dark = render.call(theme: :dark)
    refute_equal first.style, dark.style
    compact = render.call(theme: :dark, density: :compact)
    assert_equal 3, compact.style.padding
    assert_equal 4, calls
  end

  def test_rejects_invalid_components_and_impure_writes
    state = GPUI.state(0)
    bad = Class.new(GPUI::Component) do
      define_method(:render) { |_| state.value = 2 }
    end.new
    assert_raises(TypeError) { GPUI.build { |ui| ui.memoized(123) } }
    assert_raises(RuntimeError) { GPUI.build { |ui| ui.memoized(bad) } }
    assert_equal 0, state.value
  end
end
