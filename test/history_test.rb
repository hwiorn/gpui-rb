# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class HistoryTest < Minitest::Test
  def test_immutable_records_and_stale_commits
    cards = [{ "title" => "one".dup }]
    history = GPUI::History.new(cards)
    cards.first["title"].clear
    assert_equal "one", history.value.first["title"]
    assert_raises(FrozenError) { history.value.first["title"].clear }
    assert_raises(FrozenError) { history.value.first["title"] = "bad" }
    assert_raises(FrozenError) { history.value.clear }
    revision = history.revision
    refute history.commit(history.value)
    assert_equal revision, history.revision
    assert history.commit(cards, revision:)
    cards.clear
    assert_equal "", history.value.first["title"]
    refute history.commit([], revision:)
    assert history.undo
    refute history.commit([], revision:)
  end

  def test_bounded_branch_and_save_point
    history = GPUI::History.new(0, limit: 2)
    refute history.undo
    history.commit(1)
    history.save
    history.commit(2)
    history.commit(3)
    assert history.dirty?
    assert history.undo
    assert history.undo
    refute history.dirty?
    refute history.undo
    assert history.redo
    refute history.commit(2)
    assert history.redo?
    assert history.commit(1)
    refute history.redo
    refute history.dirty?
    history.reset(4)
    assert_equal 4, history.value
    refute history.undo?
    refute history.dirty?
  end

  def test_reactive_status
    history = GPUI::History.new(false)
    status = GPUI.computed { [history.value, history.undo?, history.redo?, history.dirty?] }
    assert_equal [false, false, false, false], status.value
    history.commit(true)
    assert_equal [true, true, false, true], status.value
    history.save
    assert_equal [true, true, false, false], status.value
    history.undo
    assert_equal [false, false, true, true], status.value
  end

  def test_rejection_is_atomic
    assert_raises(ArgumentError) { GPUI::History.new([], limit: 0) }
    assert_raises(TypeError) { GPUI::History.new([Object.new]) }
    history = GPUI::History.new("old")
    history.commit("new")
    assert_raises(TypeError) { history.reset(7) }
    assert_raises(TypeError) { history.commit(7) }
    assert_raises(RuntimeError) { GPUI.computed { history.undo }.value }
    assert_raises(ThreadError) do
      Thread.current.thread_variable_set(:gpui_worker, true)
      history.save
    ensure
      Thread.current.thread_variable_set(:gpui_worker, nil)
    end
    assert_equal "new", history.value
    assert history.dirty?
    assert history.undo
    assert_equal "old", history.value
  end
end
