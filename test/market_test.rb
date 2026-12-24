require "minitest/autorun"
require "gpui"

class MarketTest < Minitest::Test
  def setup
    original = GPUI.method(:run)
    owner = self
    GPUI.define_singleton_method(:run) do |**options, &block|
      owner.instance_variable_set(:@session, GPUI::Session.new(**options, &block))
    end
    load File.expand_path("../examples/market.rb", __dir__)
    refresh
    @session.start
  ensure
    GPUI.define_singleton_method(:run, original)
  end

  def teardown
    @session&.close
  end

  def refresh
    tree = JSON.parse(@session.snapshot)
    @nodes = []
    visit = lambda do |node|
      @nodes << node
      node.fetch("children", []).each(&visit)
      visit.call(node["child"]) if node["child"]
    end
    visit.call(tree)
  end

  def find_node(kind, label = nil)
    @nodes.find { |n| n["kind"] == kind && (!label || n["label"] == label) } || flunk("missing #{kind} #{label}")
  end

  def click(label)
    @session.update(find_node("button", label).fetch("id"))
    refresh
  end

  def labels
    @nodes.filter_map { |n| n["content"] }.join(" ")
  end

  def test_linked_selection_and_chart
    list = find_node("virtual_table")
    assert_equal 100_000, list.fetch("count")
    symbol = @session.rows(list["id"], 99_999, 100_000).first.first
    original = find_node("canvas")["shapes"]
    @session.select_row(list["id"], list["generation"], 99_999, false)
    refresh
    assert_includes labels, symbol
    refute_equal original, find_node("canvas")["shapes"]
    bars = find_node("canvas")["shapes"]
    @session.pointer(find_node("interactive")["id"], "move", [2.0, 10.0, 0.0, 0.0], nil, 0)
    refresh
    assert_includes labels, "T-59"
    click("5m")
    refute_equal bars, find_node("canvas")["shapes"]
    click("Line")
    assert_equal "polyline", find_node("canvas")["shapes"].last.fetch("kind")
    click("Step")
    assert_includes labels, "Tick 1"
    click("Play")
    find_node("button", "Pause")
    sleep 1.05
    @session.poll
    refresh
    assert_includes labels, "Tick 2"
    click("Pause")
    find_node("button", "Play")
  end

  def test_mark_to_market_and_price_axis
    assert_equal 0, find_node("virtual_table")["height"] % 24
    assert_includes labels, "Equity $100000.00"
    assert_includes labels, "P&L +0.00"
    assert_includes labels, "T-59"
    assert_includes labels, "T0"
    click("Buy")
    click("Step")
    refute_includes labels, "Equity $100000.00"
    refute_includes labels, "P&L +0.00"
    previous = labels[/Equity [^ ]+/]
    click("Sell")
    assert_includes labels, previous
    click("Step")
    assert_includes labels, previous
    click("15m")
    assert_includes labels, "T-883"
  end

  # allium:GPUI/MarketDetail
  def test_all_open_positions_are_reachable_and_last_page_shrinks_after_a_sale
    4.times do |index|
      list = find_node("virtual_table")
      @session.select_row(list["id"], list["generation"], index, false)
      refresh
      click("Buy")
    end
    assert_includes labels, "Open positions   4"
    assert_includes labels, "1 / 2"
    click("Next")
    assert_includes labels, "2 / 2"
    click("Prev")
    click("SIM00000   × 10")
    assert_includes labels, "SIM00000    /    Market"
    click("Next")
    click("SIM00003   × 10")
    assert_includes labels, "SIM00003    /    Market"
    click("Sell")
    assert_includes labels, "Open positions   3"
    refute @nodes.any? { |node| %w[Next Prev].include?(node["label"]) }
    click("SIM00001   × 10")
    assert_includes labels, "SIM00001    /    Market"
  end

  def test_checked_local_orders
    click("Sell")
    assert_includes labels, "Insufficient position"
    click("Buy")
    assert_includes labels, "Position 10"
    click("Sell")
    assert_includes labels, "Position 0"
    assert_includes labels, "BUY 10"
    assert_includes labels, "SELL 10"
    @session.edit(find_node("input")["id"], "0")
    refresh
    click("Buy")
    assert_includes labels, "Invalid quantity"
    @session.edit(find_node("input")["id"], "999999")
    refresh
    click("Buy")
    assert_includes labels, "Insufficient cash"
    assert_includes labels, "$100000.00"
  end
end
