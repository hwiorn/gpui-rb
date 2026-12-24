require "minitest/autorun"
require "gpui"

class PatchTest < Minitest::Test
  def test_callback_transfers_changed_children_only
    count = 0
    session = GPUI::Session.new do |ui|
      ui.text("unchanged" * 500)
      ui.text(count.to_s)
      ui.button("+") { count += 1 }
      ui.button("ignore") {}
      ui.text("extra") if count > 1
    end
    initial = session.snapshot
    patch = session.update(0)
    assert_operator patch.bytesize, :<, initial.bytesize
    assert_equal 1, count
    changes = JSON.parse(patch).fetch("patch")
    assert_equal [1], changes.map(&:first)
    assert_equal "1", changes.first.last.fetch("content")
    assert_equal [], JSON.parse(session.update(1)).fetch("patch")
    assert_equal 5, JSON.parse(session.update(0)).fetch("replace").fetch("children").size
  end
end
