# frozen_string_literal: true
require "minitest/autorun"
require "gpui"

class DropFilesTest < Minitest::Test
  # allium:GPUI/DropFiles
  def test_routes_to_current_target_without_opening_files
    seen = []
    state = GPUI.state("before")
    session = GPUI::Session.new do |ui|
      ui.file_drop(on_drop: ->(paths) { seen << paths; state.value = paths.join(",") }) { |b| b.text(state.value) }
      ui.file_drop(on_drop: ->(_) { flunk "wrong target" }) { |b| b.text("other") }
    end
    first = JSON.parse(session.snapshot).fetch("children").first
    assert_equal "file_drop", first["kind"]
    paths = ["/path/not-present", +"/대상", "/two words"]
    patch = JSON.parse(session.drop_files(first.fetch("id"), paths))
    paths[1].clear
    assert_equal "/path/not-present,/대상,/two words", patch.dig("patch",0,1,"child","children",0,"content")
    assert_equal ["/path/not-present", "/대상", "/two words"], seen.fetch(0)
    assert seen[0].frozen?
    assert seen[0].all?(&:frozen?)
  end

  def test_validation_and_routing
    app = GPUI::Windows.new
    events = []
    2.times do |i|
      app.window { |ui| ui.file_drop(on_drop: ->(paths) { events << [i, paths] }) { |b| b.text("drop here") } }
    end
    app.frames
    app.open(8,0)
    app.open(10,1)
    app.fetch(10).drop_files(0, ["/b"])
    assert_equal [[1, ["/b"]]], events
    [[], ["x\0y"], ["a"] * 1025, [""], ["\xff".b]].each do |paths|
      assert_raises(ArgumentError) { app.fetch(8).drop_files(0,paths) }
    end
    assert_raises(TypeError) { app.fetch(8).drop_files(0, [:bad]) }
    assert_raises(KeyError) { app.fetch(8).drop_files(-1, ["/a"]) }
    assert_equal 1, events.size
    assert_raises(TypeError) { GPUI.build { |ui| ui.file_drop(on_drop: nil) { |b| b.text("bad") } } }
  ensure
    app.shutdown
  end
end
