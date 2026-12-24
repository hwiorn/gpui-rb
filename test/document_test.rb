require "tmpdir"
require "minitest/autorun"
require "gpui"

class DocumentTest < Minitest::Test
  def test_computed_undo_and_redo_availability_track_history
    doc = GPUI::Document.new(name: "edit")
    controls = GPUI.computed { [doc.undo?, doc.redo?] }
    assert_equal [false, false], controls.value
    doc.text = "한글"
    assert_equal [true, false], controls.value
    assert doc.undo
    assert_equal [false, true], controls.value
    assert doc.redo
    assert_equal [true, false], controls.value
  end

  def test_rejected_find_cannot_corrupt_the_next_search
    doc = GPUI::Document.new(name: "find", text: "ABBA")
    assert_equal 0...1, doc.find("A")
    assert_raises(RuntimeError) { GPUI.computed { doc.find("B") }.value }
    assert_equal 0...1, doc.selection
    assert_equal 3...4, doc.find_next
  end

  # allium:GPUI/Document allium:GPUI/AtomicHistory
  def test_only_explicit_searches_issue_new_native_requests
    doc = GPUI::Document.new(name: "requests", text: "한국어")
    session = GPUI::Session.new { |ui| ui.input(doc) }
    field = -> { JSON.parse(session.snapshot).fetch("children").first }
    revision = -> { field.call.fetch("search_revision") }
    assert_equal 0, revision.call
    assert_nil doc.find_next
    assert_equal 0, revision.call
    doc.find("한국")
    assert_equal [0, 6], field.call.fetch("selection")
    assert_equal 1, revision.call
    assert_raises(RuntimeError) { GPUI.computed { doc.find("어") }.value }
    assert_equal 1, revision.call
    doc.find_next
    assert_equal 2, revision.call
    doc.text = "영어"
    assert_nil field.call["selection"]
    assert_equal 2, revision.call
    assert_nil doc.find_next
    assert_equal 3, revision.call
  ensure
    session&.close
  end

  def test_long_prefix_and_grapheme_boundaries_in_find_and_replace
    prefix = "a" * 4000
    doc = GPUI::Document.new(name: "unicode", text: prefix + "a\u0301🍐👨‍👨‍👦👨")
    assert_nil doc.find(("a" * 250) + "b")
    assert_equal 4003...4004, doc.find("👨")
    assert_equal 1, doc.replace_all("👨", "가")
    assert_equal 0, doc.replace_all("\u0301", "x")
    assert_equal 1000, doc.replace_all("aaaa", "-")
    assert_equal "-" * 1000 + "a\u0301🍐👨‍👨‍👦가", doc.text
    assert_equal 1000...1001, doc.find("a\u0301")
    assert_equal [1000, 1003], doc.byte_selection
  end

  def test_explicit_import_and_exclusive_copy
    Dir.mktmpdir do |dir|
      path = File.join(dir, "한글.txt")
      File.binwrite(path, "서울 🌐\r\n")
      doc = GPUI::Document.import(path: path)
      assert_equal "한글.txt", doc.name
      assert_equal "서울 🌐\r\n", doc.text
      refute doc.dirty?
      doc.text = "변경"
      assert_raises(Errno::EEXIST) { doc.export_copy(path: path) }
      assert_equal "서울 🌐\r\n".b, File.binread(path)
      target = File.join(dir, "copy")
      assert_equal 6, doc.export_copy(path: target)
      assert_equal "변경".b, File.binread(target)
      assert doc.dirty?
      assert doc.undo
      refute doc.dirty?
    end
  end

  def test_rejects_special_and_invalid_files
    Dir.mktmpdir do |dir|
      path = File.join(dir, "input")
      link = File.join(dir, "link")
      File.binwrite(path, "ok")
      File.symlink(path, link)
      assert_raises(ArgumentError) { GPUI::Document.import(path: link) }
      assert_raises(ArgumentError) { GPUI::Document.import(path: dir) }
      if File.respond_to?(:mkfifo)
        pipe = File.join(dir, "pipe")
        File.mkfifo(pipe)
        assert_raises(ArgumentError) { GPUI::Document.import(path: pipe) }
      end
      ["\xff".b, "x\0y", "a" * 1_048_577].each do |data|
        File.binwrite(path, data)
        assert_raises(ArgumentError) { GPUI::Document.import(path: path) }
      end
      doc = GPUI::Document.new(name: "large", text: "x" * 1_048_577)
      assert_raises(ArgumentError) { doc.export_copy(path: path + ".copy") }
      refute File.exist?(path + ".copy")
    end
  end

  def test_graphemes_and_wrap
    doc = GPUI::Document.new(name: "note", text: "👩‍💻 é\n👩‍💻")
    assert_nil doc.find("👩")
    assert_nil doc.find("e")
    assert_equal 0...1, doc.find("👩‍💻")
    assert_equal 4...5, doc.find_next
    assert_equal 0...1, doc.find_next
    assert doc.replace("한")
    assert_equal "한 é\n👩‍💻", doc.value
    assert_equal 2, doc.line_count
    assert_nil doc.selection
    assert doc.undo
    assert_equal 2, doc.replace_all("👩‍💻", "한")
    refute doc.redo?
    assert_equal "한 é\n한", doc.text
    assert doc.undo
    assert doc.redo
    assert_equal "한 é\n한", doc.text
  end

  def test_save_tabs_and_history
    a = GPUI::Document.new(name: "a", text: "one")
    b = GPUI::Document.new(name: "b")
    active = a
    session = GPUI::Session.new { |ui| ui.input(active, multiline: true, visible_lines: 12, line_numbers: true) }
    node = JSON.parse(session.snapshot)["children"].first
    assert_equal [12, true], node.values_at("visible_lines", "line_numbers")
    session.edit(node.fetch("id"), "👩‍💻 two")
    assert a.dirty?
    a.find("two")
    assert_equal [12, 15], JSON.parse(session.snapshot).dig("children", 0, "selection")
    active = b
    id = JSON.parse(session.snapshot).dig("children", 0, "id")
    refute_equal id, node.fetch("id")
    session.edit(id, "three")
    assert_equal "three", b.save
    refute b.dirty?
    assert a.undo
    refute a.dirty?
    assert_equal "three", b.text
    assert b.undo
    assert b.dirty?
    105.times { |i| a.text = i.to_s }
    100.times { assert a.undo }
    refute a.undo?
  end

  def test_keyboard_history_uses_current_document
    a = GPUI::Document.new(name: "a", text: "one")
    b = GPUI::Document.new(name: "b", text: "two")
    field = a
    changes = []
    session = GPUI::Session.new { |ui| ui.input(field, on_change: ->(s) { changes << s }) }
    session.snapshot
    session.edit(a.object_id, "edited")
    field = b
    session.snapshot
    assert_raises(IndexError) { session.document_history(a.object_id, false) }
    session.document_history(b.object_id, false)
    assert_equal "two", b.text
    field = a
    session.snapshot
    session.document_history(a.object_id, false)
    assert_equal "one", a.text
    assert a.redo
    assert_equal "edited", a.text
    assert_equal %w[edited one], changes
  end

  def test_saving_invalidates_dirty_indicator
    doc = GPUI::Document.new(name: "a")
    dirty = GPUI.computed { doc.dirty? }
    doc.text = "change"
    assert dirty.value
    doc.save
    refute dirty.value
  end

  def test_limits
    d = GPUI::Document.new(name: "x")
    assert_raises(ArgumentError) { d.find("") }
    assert_raises(ArgumentError) { d.replace_all("", "x") }
    assert_raises(TypeError) { d.text = nil }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.input(d, visible_lines: 1) } }
    [-1,0,101].each do |n|
      assert_raises(ArgumentError) { GPUI.build { |ui| ui.input(d, visible_lines: n, multiline: true) } }
    end
    assert_raises(TypeError) { GPUI.build { |ui| ui.input(d, multiline: true, line_numbers: 1) } }
  end
end
