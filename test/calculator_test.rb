require "minitest/autorun"
require "gpui"

class CalculatorTest < Minitest::Test
  def setup
    api = GPUI.dup
    api.define_singleton_method(:run) { |**options, &block| GPUI::Session.new(**options, &block) }
    sandbox = Module.new
    sandbox.const_set(:GPUI, api)
    path = File.expand_path("../examples/calculator.rb", __dir__)
    @session = sandbox.module_eval(File.read(path), path)
    @frame = JSON.parse(@session.snapshot)
    @session.start
  end

  def teardown
    @session.close
  end

  def nodes(node = @frame)
    [node] + [*node["children"], node["child"]].compact.flat_map { |child| nodes(child) }
  end

  def press(*labels)
    labels.each do |label|
      id = nodes.find { |node| node["label"] == label }.fetch("id")
      @frame = JSON.parse(@session.snapshot(id))
    end
  end

  def key(*names)
    names.each do |name|
      id = nodes.find { |node| node["kind"] == "interactive" }.fetch("id")
      @session.key(id, "key_down", name)
      @frame = JSON.parse(@session.snapshot)
    end
  end

  def result
    nodes.find { |node| node["kind"] == "text" && node["size"] >= 24 }
  end

  # allium:GPUI/CompactControls
  def test_readout_and_control_alignment
    assert_equal "right", result.dig("style", "text_align")
    keys = nodes.select { |node| node["kind"] == "button" }
    assert keys.size >= 16
    assert keys.all? { |button| button.dig("style", "text_align") == "center" }
  end

  def test_keyboard_and_button_sequences
    key("2", ".", "5", "6", "backspace", "*", "4", "enter")
    assert_equal "10", result["content"]
    press("/", "0", "=")
    assert_equal "Error", result["content"]
    key("8", "-", "3", "=")
    assert_equal "5", result["content"]
    key("escape")
    assert_equal "0", result["content"]
    press("2", "+", "3", "=")
    assert_equal "5", result["content"]
  end
end
