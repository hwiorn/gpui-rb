require "minitest/autorun"
require "gpui"

class NavigationTest < Minitest::Test
  def setup
    @nav = GPUI::Navigation.new(:list, routes: %i[list detail edit])
  end

  def test_forbidden_navigation_does_not_change_history_or_cursor
    @nav.push(:detail)
    @nav.push(:edit)
    @nav.back
    version = @nav.revision
    [-> { @nav.push(:list) }, -> { @nav.back }, -> { @nav.forward }, -> { @nav.reset }].each do |operation|
      assert_raises(RuntimeError) { GPUI.computed { operation.call }.value }
      assert_equal [:detail, version, true, true], [@nav.current, @nav.revision, @nav.back?, @nav.forward?]
    end
    assert @nav.forward
    assert_equal :edit, @nav.current
  end

  def test_history_and_stale_transitions
    refute @nav.back
    first = @nav.revision
    assert @nav.push(:detail)
    refute @nav.push(:detail)
    assert @nav.back
    refute @nav.push(:edit, revision: first)
    assert @nav.forward
    assert_equal :detail, @nav.current
    assert @nav.back
    assert @nav.push(:edit)
    refute @nav.forward
    assert @nav.reset
    refute @nav.back
    assert_equal :list, @nav.current
  end

  def test_invalid_routes
    assert_raises(ArgumentError) { GPUI::Navigation.new(:list, routes: [:list, :list]) }
    assert_raises(ArgumentError) { GPUI::Navigation.new(:missing, routes: [:list]) }
    assert_raises(ArgumentError) { @nav.push(:missing) }
    assert_equal :list, @nav.current
  end
end
