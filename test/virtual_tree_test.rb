# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class VirtualTreeTest < Minitest::Test
  def test_leaf_discovery_updates_all_views_once
    loads = []
    tree = GPUI::Tree.new(%w[A B]) { |path| loads << path; [] }
    owner = GPUI::Session.new { |ui| ui.virtual_tree(tree) }
    peer = GPUI::Session.new { |ui| ui.virtual_tree(tree) }
    plain = GPUI::Session.new { |ui| ui.tree(tree) }
    frame = JSON.parse(owner.snapshot)
    peer.snapshot
    plain.snapshot
    [owner, peer, plain].each(&:start)
    assert_equal [["+ A"], ["+ B"]], peer.rows(0, 0, 2)
    updated = JSON.parse(owner.select_row(0, frame.dig("children", 0, "generation"), 0))
    assert peer.busy?
    assert plain.busy?
    peer.poll
    assert_equal [["  A"], ["+ B"]], peer.rows(0, 0, 2)
    assert_equal "  A", JSON.parse(plain.poll).dig("patch", 0, 1, "children", 0, "label")
    owner.select_row(0, updated.dig("patch", 0, 1, "generation"), 0)
    assert_equal [["A"]], loads
    refute peer.busy?
    refute plain.busy?
  ensure
    [owner, peer, plain].compact.each(&:close)
  end

  def test_large_tail_is_indexed
    loads = []
    tree = GPUI::Tree.new(Array.new(100_000) { |i| "R#{i}" }) do |path|
      loads << path
      ["Child"]
    end
    def tree.each_visible
      raise "unexpected full scan"
    end
    session = GPUI::Session.new { |ui| ui.virtual_tree(tree, title: "Asset", height: 180) }
    first = JSON.parse(session.snapshot).fetch("children").first
    assert_equal ["Asset"], first.fetch("headers")
    assert_equal 100_000, first.fetch("count")
    assert_equal 180, first.fetch("height")
    assert_equal [["+ R99998"], ["+ R99999"]], session.rows(0, 99_998, 100_000)
    assert_empty loads
    session.select_row(0, first.fetch("generation"), 99_998)
    assert_equal [["R99998"]], loads
    assert_equal [["- R99998"], ["  + Child"], ["+ R99999"]], session.rows(0, 99_998, 100_001)
    session.select_row(0, first.fetch("generation"), 99_999)
    assert_equal 1, loads.size
  end

  def test_nested_expansion_leaf_and_stale_activation
    calls = []
    hits = []
    tree = GPUI::Tree.new(%w[A B]) do |path|
      calls << path
      { ["A"] => %w[C D], %w[A C] => ["E"], ["B"] => ["F"] }.fetch(path, [])
    end
    render = -> { GPUI.build { |ui| ui.virtual_tree(tree) { |path| hits << path } }.children.first }
    stale = render.call
    tree.toggle(["A"])
    stale.activation.call(1)
    assert_equal [["A"]], calls
    render.call.activation.call(3)
    render.call.activation.call(1)
    render.call.activation.call(2)
    assert_equal [%w[A C E]], hits
    assert_equal 6, render.call.model.count
    render.call.activation.call(0)
    assert_equal 3, render.call.model.count
    render.call.activation.call(0)
    labels = []
    render.call.model.each_range(0, 6) { |_, cells| labels << cells.first.strip }
    assert_equal ["- A", "- C", "E", "+ D", "- B", "+ F"], labels
    assert_equal 4, calls.size
  end

  def test_deep_chain_and_empty_tree
    tree = GPUI::Tree.new(["root"]) { ["child"] }
    path = ["root"]
    100.times do
      tree.toggle(path)
      path << "child"
    end
    model = GPUI.build { |ui| ui.virtual_tree(tree) }.children.first.model
    assert_equal 101, model.count
    model.each_range(100, 101) { |_, cells| assert_equal ["#{'  ' * 100}+ child"], cells }
    empty = GPUI::Tree.new([]) { flunk }
    assert_equal 0, GPUI.build { |ui| ui.virtual_tree(empty) }.children.first.model.count
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.virtual_tree(empty, height: 0) } }
  end
end
