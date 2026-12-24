# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "../script/element_inventory"

class ElementInventoryTest < Minitest::Test
  EXPECTED = %w[box::build box::Widget::new box::Widget::size box::Widget::layout].freeze
  DOC = <<~MD
    **Ruby (1)** **Scoped (2)** **Managed (0)** **Hidden (1)**
    ## [`box`](https://example.org/box.rs?plain=1)
    | Owner | Route | Declared names | Ruby equivalent or boundary |
    | --- | --- | --- | --- |
    | free | Ruby | `build` | Builder. [RBS](../sig/ui.rbs) |
    | `Widget` | Scoped | `new`, `size` | Limited. [RBS](../sig/ui.rbs) |
    | `Widget` | Hidden | `layout` | Internal. |
  MD

  def check(text)
    Dir.mktmpdir do |dir|
      Dir.mkdir(File.join(dir, "sig"))
      Dir.mkdir(File.join(dir, "docs"))
      File.write(File.join(dir, "sig/ui.rbs"), "class Widget\nend\n")
      path = File.join(dir, "docs/test.md")
      File.write(path, text)
      ElementInventory.verify(path, EXPECTED)
    end
  end

  def test_groups_and_routes
    assert_equal EXPECTED.zip(%w[Ruby Scoped Scoped Hidden]).to_h, check(DOC)
  end

  def test_drift
    {
      "`Widget`" => "`Other`", "`new`" => "`size`", "`size`" => "`other`",
      "ui.rbs" => "missing.rbs", "[RBS](../sig/ui.rbs)" => "", "Scoped (2)" => "Scoped (1)",
      "| Scoped |" => "| None |", "/box.rs" => "/wrong.rs", "Hidden (1)" => ""
    }.each do |from, to|
      assert_raises(ArgumentError, from) { check(DOC.sub(from, to)) }
    end
  end

  def test_only_methods_survive_file_moves
    assert_equal %w[b::open b::Widget::render],
                 ElementInventory.extra(%w[a::open a::Widget::new], %w[b::open b::Widget::new b::Widget::render])
  end

  def test_sha_covers_exact_order_and_final_lf
    text = "Upstream SHA-256: `#{Digest::SHA256.hexdigest("a::b\nc::d\n")}`"
    ElementInventory.verify_sha(text, "Upstream", %w[a::b c::d])
    assert_raises(ArgumentError) { ElementInventory.verify_sha(text, "Upstream", %w[c::d a::b]) }
  end
end
