# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class ClipboardContentTest < Minitest::Test
  PNG = "\x89PNG\r\n\x1A\nrest".b.freeze

  def teardown
    @app&.shutdown
    @driver&.close
  end

  # allium:GPUI/CopyImage
  def test_copy_image_queues_the_exact_bytes
    refused = lambda do
      GPUI.desktop.copy_image(PNG)
      GPUI.desktop.copy_image(GPUI::ImageAsset.new(PNG))
      assert_raises(TypeError) { GPUI.desktop.copy_image(nil) }
      ["", "text", PNG + ("x" * 4_194_304)].each do |bad|
        assert_raises(ArgumentError) { GPUI.desktop.copy_image(bad) }
      end
    end
    @app = GPUI::Windows.new
    @app.window(on_open: refused) { |ui| ui.text("x") }
    @app.open(1, 0)
    wire = {"kind" => "copy_image", "bytes" => PNG.unpack1("H*")}
    assert_equal [wire, wire], @app.effects.map { |_, json| JSON.parse(json) }
  end

  # allium:GPUI/PasteImage
  def test_paste_image_replies_with_a_displayable_asset
    seen = []
    ask = -> { 4.times { GPUI.desktop.paste_image { |image| seen << image } } }
    @driver = GPUI::Testing::Driver.new(on_open: ask) do |ui|
      seen.compact.each { |image| ui.image_bytes(image.bytes) }
      ui.text(seen.length.to_s)
    end
    [5, "text", ["x"]].each { |bad| assert_raises(ArgumentError) { @driver.reply(:paste_image, bad) } }
    @driver.reply(:paste_image, nil)
    @driver.reply(:paste_image, PNG)
    assert @driver.reply(:paste_image, GPUI::ImageAsset.new(PNG)).text?("3")
    assert_equal [nil, PNG, PNG], seen.map { |image| image&.bytes }
    assert_instance_of GPUI::ImageAsset, seen.last
  end

  # allium:GPUI/PastePaths
  def test_paste_paths_replies_with_frozen_paths
    seen = []
    ask = -> { 2.times { GPUI.desktop.paste_paths { |paths| seen << paths } } }
    @driver = GPUI::Testing::Driver.new(on_open: ask) { |ui| ui.text("x") }
    ["a", [], [""], [1]].each { |bad| assert_raises(ArgumentError) { @driver.reply(:paste_paths, bad) } }
    @driver.reply(:paste_paths, ["/mock/a", "/mock/b"])
    @driver.reply(:paste_paths, nil)
    assert_equal [["/mock/a", "/mock/b"], nil], seen
    assert_predicate seen.first, :frozen?
    assert seen.first.all?(&:frozen?)
  end

  def test_result_blocks_are_required
    missing = lambda do
      assert_raises(ArgumentError) { GPUI.desktop.paste_image }
      assert_raises(ArgumentError) { GPUI.desktop.paste_paths }
    end
    @driver = GPUI::Testing::Driver.new(on_open: missing) { |ui| ui.text("x") }
    assert_empty @driver.pending_requests
  end
end
