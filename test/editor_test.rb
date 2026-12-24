require "minitest/autorun"
require "gpui"

class EditorTest < Minitest::Test
  def test_nested_events
    edits = []
    note = GPUI.state("note")
    session = GPUI::Session.new do |ui|
      ui.column do |c|
        c.input(note, multiline: true, wrap: true,
                on_change: ->(s) { edits << [:change, s, note.value] },
                on_submit: ->(s) { edits << [:submit, s] })
        c.text(note.value)
      end
    end
    field = JSON.parse(session.snapshot).dig("children", 0, "children", 0)
    assert field.fetch("wrap")
    refute field.fetch("read_only")
    assert field.fetch("submit")
    id = field.fetch("id")
    text = "hello\n🌐"
    frame = JSON.parse(session.edit(id, text))
    assert_equal text, frame.dig("children", 0, "children", 1, "content")
    session.edit(id, text)
    session.submit(id)
    assert_equal [[:change, text, text], [:submit, text]], edits
    assert_raises(IndexError) { session.submit(-1) }
  end

  def test_read_only
    note = GPUI.state("a")
    session = GPUI::Session.new { |ui| ui.input(note, read_only: true, on_change: ->(_) { flunk }) }
    field = JSON.parse(session.snapshot).fetch("children").first
    assert field.fetch("read_only")
    refute field.fetch("wrap")
    assert_raises(ArgumentError) { session.edit(field.fetch("id"), "bad") }
    assert_equal "a", note.value
  end

  def test_callback_isolation_and_submission_error
    a = GPUI.state("a")
    b = GPUI.state("b")
    error = RuntimeError.new("submit failed")
    session = GPUI::Session.new do |ui|
      ui.input(a, on_change: ->(_) { flunk })
      ui.input(b, on_submit: ->(_) { raise error })
    end
    session.snapshot
    session.edit(b.object_id, "new")
    assert_equal "a", a.value
    assert_equal "new", b.value
    assert_same error, assert_raises(RuntimeError) { session.submit(b.object_id) }
  end

  def test_validation
    note = GPUI.state("")
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.input(note, wrap: true) } }
    [{ read_only: 0 }, { wrap: 1 }, { on_change: :method }, { on_submit: false }].each do |opts|
      assert_raises(TypeError) { GPUI.build { |ui| ui.input(note, **opts) } }
    end
  end
end
