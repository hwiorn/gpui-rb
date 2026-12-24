require "tmpdir"
require "minitest/autorun"
require "gpui"
require "gpui/testing"

class StudioTest < Minitest::Test
  def test_reopen_capacity_and_confirm_before_discarding_modified_buffers
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/studio.rb", __dir__))
    app.press("New").press("New").fill("Document text", "Unsaved text")
    assert_raises(ArgumentError) { app.press("New") }
    app.press("Close tab").press("Cancel")
    assert app.text?("Unsaved text")
    app.press("Close tab").press("notes.md")
    refute app.text?("Discard")
    app.press("5 · note-5.md")
    assert app.text?("Unsaved text")
    app.press("Close tab").press("Discard")
    assert app.text?("4 / 5 documents")
    assert app.press("New").text?("5 · note-6.md")
    4.times { app.press("Close tab") }
    assert app.text?("1 / 5 documents")
    assert_raises(ArgumentError) { app.press("Close tab") }
  ensure
    app&.close
  end

  def test_file_actions_and_cancel
    original = GPUI.method(:run)
    workspace = []
    GPUI.define_singleton_method(:run) { |**opts, &render| workspace << GPUI::Session.new(**opts, &render) }
    load File.expand_path("../examples/studio.rb", __dir__)
    session = workspace.fetch(0)
    nodes = ->(item) { [item] + item.fetch("children", []).flat_map { |child| nodes.call(child) } }
    frame = -> { nodes.call(JSON.parse(session.snapshot)) }
    button = ->(label) { frame.call.find { |n| n["label"] == label } }
    click = ->(label) { session.snapshot(button.call(label).fetch("id")) }
    editor = -> { frame.call.find { |n| n["placeholder"] == "Document text" } }
    reply = lambda do |label, kind, data|
      click.call(label)
      request = JSON.parse(session.drain_effects.fetch(0), symbolize_names: true)
      assert_equal kind, request.fetch(:kind)
      session.reply(request.fetch(:ticket), JSON.generate(data), nil)
    end
    session.snapshot
    assert_empty session.drain_effects
    click.call("New")
    assert_empty editor.call.fetch("content")
    session.edit(editor.call.fetch("id"), "draft")
    reply.call("Import…", "choose_paths", nil)
    assert_equal "draft", editor.call.fetch("content")
    Dir.mktmpdir do |dir|
      path = File.join(dir, "long-file-name-" * 5 + ".txt")
      reply.call("Import…", "choose_paths", [path])
      assert_equal "draft", editor.call.fetch("content")
      File.binwrite(path, "🌏")
      reply.call("Import…", "choose_paths", [path])
      assert_equal "🌏", editor.call.fetch("content")
      assert button.call("New")["disabled"]
      assert button.call("Import…")["disabled"]
      session.edit(editor.call.fetch("id"), "updated")
      reply.call("Export copy…", "save_path", nil)
      reply.call("Export copy…", "save_path", path)
      assert_equal "🌏".b, File.binread(path)
      target = path + ".copy"
      click.call("Export copy…")
      request = JSON.parse(session.drain_effects.fetch(0))
      click.call("main.rb")
      session.reply(request.fetch("ticket"), JSON.generate(target), nil)
      assert_includes editor.call.fetch("content"), "def "
      long_tab = frame.call.find { |n| n["tooltip"] == File.basename(path) }
      assert_operator long_tab.fetch("label").grapheme_clusters.length, :<=, 14
      click.call(long_tab.fetch("label"))
      assert frame.call.any? { |n| n["content"] == "Modified" }
      assert_equal "updated", File.binread(target)
      click.call("Undo")
      assert_equal "🌏", editor.call.fetch("content")
    end
  ensure
    GPUI.define_singleton_method(:run, original)
  end

  def test_workspace
    original = GPUI.method(:run)
    workspace = []
    GPUI.define_singleton_method(:run) { |**opts, &render| workspace << GPUI::Session.new(**opts, &render) }
    load File.expand_path("../examples/studio.rb", __dir__)
    session = workspace.fetch(0)
    nodes = lambda do |item|
      [item] + item.fetch("children", []).flat_map { |child| nodes.call(child) }
    end
    frame = -> { nodes.call(JSON.parse(session.snapshot)) }
    click = ->(label) { session.snapshot(frame.call.find { |n| n["label"] == label }.fetch("id")) }
    field = -> { frame.call.find { |n| n["line_numbers"] } }
    labels = frame.call.filter_map { |n| n["label"] }
    assert_equal labels.uniq, labels
    initial = field.call.fetch("content")
    assert_includes initial, "def "
    session.edit(field.call.fetch("id"), "hello hello")
    click.call("notes.md")
    refute_equal "hello hello", field.call.fetch("content")
    click.call("main.rb")
    assert_equal "hello hello", field.call.fetch("content")
    { "Find" => "hello", "Replace with" => "world" }.each do |placeholder, value|
      session.edit(frame.call.find { |n| n["placeholder"] == placeholder }.fetch("id"), value)
    end
    click.call("Next")
    assert_equal [0,5], field.call.fetch("selection")
    click.call("Replace")
    assert_equal "world hello", field.call.fetch("content")
    click.call("All")
    assert_equal "world world", field.call.fetch("content")
    click.call("Undo")
    assert_equal "world hello", field.call.fetch("content")
    click.call("Redo")
    click.call("Save")
    assert frame.call.any? { |n| n["content"] == "Saved in memory" }
    session.edit(field.call.fetch("id"), '"x"' + "́")
    assert_equal '"x"' + "́", field.call.fetch("content")
    session.edit(field.call.fetch("id"), "A" * 262_145)
    assert_empty field.call.fetch("highlights")
  ensure
    GPUI.define_singleton_method(:run, original)
  end
end
