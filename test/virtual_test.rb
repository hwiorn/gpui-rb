require "minitest/autorun"
require "gpui"

class VirtualTest < Minitest::Test
  def test_lazy_viewport
    reads = []
    model = GPUI::TableModel.new(["ID"], count: 100_000) { |i| reads << i; [i.to_s] }
    session = GPUI::Session.new { |ui| ui.virtual_table(model, height: 220) }
    node = JSON.parse(session.snapshot).fetch("children").first
    assert_equal "virtual_table", node.fetch("kind")
    assert_equal 100_000, node.fetch("count")
    assert_empty reads
    id = node.fetch("id")
    assert_equal [["99998"], ["99999"]], session.rows(id, 99_998, 100_000)
    assert_equal [99_998, 99_999], reads
    assert_raises(IndexError) { session.rows(id, 0, 100_001) }
    assert_raises(IndexError) { session.rows(id, 2, 1) }
    assert_raises(IndexError) { session.rows(id, 0, 5000) }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.virtual_table(model, height: 0) } }
  end

  def test_failure
    model = GPUI::TableModel.new(["ID"], count: 3) { raise IOError, "missing" }
    session = GPUI::Session.new { |ui| ui.virtual_table(model) }
    session.snapshot
    assert_raises(IOError) { session.rows(0, 0, 2) }
  end
end
