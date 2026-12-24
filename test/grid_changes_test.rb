# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class GridChangesTest < Minitest::Test
  # allium:GPUI/GridBatch
  def test_one_projection_and_stable_key
    klass = Class.new(GPUI::DataGrid) do
      attr_reader :projections

      def project(...)
        @projections = (@projections || 0) + 1
        super
      end
    end
    grid = klass.new(%w[Label Number], rows: [["red", 1], ["red", 2], ["blue", 3]], key: 1)
    grid.select(2)
    grid.search("red")
    grid.sort_by(1, direction: :desc)
    before = grid.projections
    changes = [["red".dup, 4]]
    assert grid.apply(insert: changes, update: [["red apple", 2]], delete: [1], revision: grid.revision)
    changes.first.first.clear
    assert_equal before + 1, grid.projections
    assert_equal ["red apple", 2], grid.selected
    assert_equal 3, grid.total
    assert_equal 2, grid.count
    assert_equal "red", grid.query
    assert_equal({ 1 => :desc }, grid.order)
    grid.select(4)
    assert_equal ["red", 4], grid.selected
    assert_predicate grid.selected.first, :frozen?
    grid.apply(delete: [4])
    assert_equal 2, grid.selected_key
  end

  # allium:GPUI/GridBatch
  def test_invalid_changes_never_publish
    grid = GPUI::DataGrid.new(["ID"], rows: [[1], [2]])
    rev = grid.revision
    refute grid.apply
    refute grid.apply(delete: [1], revision: rev + 1)
    assert_raises(ArgumentError) { grid.apply(insert: [[2]]) }
    assert_raises(ArgumentError) { grid.apply(insert: [[3]], delete: [3]) }
    assert_raises(ArgumentError) { grid.apply(delete: [1, 1]) }
    assert_raises(ArgumentError) { grid.apply(update: [[1]], delete: [1]) }
    assert_raises(ArgumentError) { grid.apply(update: [[1], [1]]) }
    assert_raises(ArgumentError) { grid.apply(insert: [[4]], update: [[]]) }
    assert_raises(TypeError) { grid.apply(delete: nil) }
    assert_raises(KeyError) { grid.apply(insert: [[3]], delete: [7]) }
    assert_raises(KeyError) { grid.apply(delete: [1], update: [[8]]) }
    assert_equal rev, grid.revision
    assert_equal 2, grid.total
    assert_equal [1], grid.selected
  end

  def test_a_revision_only_observer_sees_each_committed_change
    grid = GPUI::DataGrid.new(["ID"], rows: [[1]])
    revision = GPUI.computed { grid.revision }
    original = revision.value
    assert grid.apply(insert: [[2]], revision: original)
    assert_equal original + 1, revision.value
    refute grid.apply(delete: [1], revision: original)
    assert_equal original + 1, revision.value
  end

  # allium:GPUI/InventoryChanges
  def test_create_cancel_and_delete
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/inventory.rb", __dir__))
    app.press("New product").press("Cancel")
    assert app.text?("100000 of 100000 records")
    app.press("New product")
    assert_match(/disabled button/, assert_raises(ArgumentError) { app.press("Add product") }.message)
    assert app.text?("100000 of 100000 records")
    app.fill("Product name", "  Paper clips  ").press("Add product")
    assert app.text?("100001 of 100001 records")
    assert app.text?("INV-100001")
    assert app.text?("Paper clips · Bin A01")
    app.press("Delete").press("Cancel")
    assert_match(/unknown button/, assert_raises(ArgumentError) { app.press("Confirm delete") }.message)
    assert app.text?("100001 of 100001 records")
    assert app.text?("INV-100001")
    app.press("Delete").press("Confirm delete")
    assert app.text?("100000 of 100000 records")
    refute app.text?("INV-100001")
    app.press("New product")
    assert app.text?("INV-100002")
  ensure
    app&.close
  end
end
