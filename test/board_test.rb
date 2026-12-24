# frozen_string_literal: true

require "gpui/testing"
require "minitest/autorun"
require "tmpdir"

class BoardTest < Minitest::Test
  def setup
    @app = GPUI::Testing::Driver.load(File.expand_path("../examples/board.rb", __dir__))
  end

  def teardown
    @app.close
  end

  def add(title)
    @app.press("New card").fill("Card title", title).fill("Owner", "서현").press("Add card")
    assert @app.text?(title)
  end

  def save_as(path)
    @app.press("Save as…")
    assert_equal [:save_path], @app.pending_requests
    @app.reply(:save_path, path)
  end

  # allium:GPUI/Workbench
  def test_keyboard_accessible_lanes_history_and_filter
    assert @app.text?("6 cards")
    assert @app.text?("Ready · 2")
    @app.command(:new_card).press("Add card")
    assert @app.text?("Give the card a title")
    @app.fill("Card title", "검색 개선").fill("Owner", "Eun").submit("Owner")
    assert @app.text?("Ready · 3")
    assert @app.text?("7 cards")
    @app.fill("Filter cards", "eUN")
    assert @app.text?("1 of 7 cards")
    @app.press("검색 개선").press("Move to Doing")
    assert @app.text?("Doing · 1")
    @app.press("Clear").press("검색 개선").fill("Card title", "Review search").press("Apply")
    assert @app.text?("Review search")
    @app.command(:undo)
    assert @app.text?("검색 개선")
    @app.command(:redo).press("Review search").press("Delete")
    assert_equal [:prompt], @app.pending_requests
    @app.reply(:prompt, nil)
    assert @app.text?("Review search")
    @app.press("Delete").reply(:prompt, 1)
    refute @app.text?("Review search")
    assert @app.text?("6 cards")
    @app.press("Undo")
    assert @app.text?("Review search")
  end

  def test_drag_targets_the_visible_card_and_retains_history
    @app.drag(0, to: 2)
    assert @app.text?("Done · 3")
    assert @app.text?("Ready · 1")
    assert @app.text?("Unsaved changes")
    @app.press("Undo")
    assert @app.text?("Ready · 2")
    assert @app.text?("No unsaved changes")
    @app.press("Redo")
    assert @app.text?("Done · 3")
    @app.fill("Filter cards", "no such work item")
    assert @app.text?("0 of 6 cards")
    @app.press("Clear").resize(680, 480)
    assert @app.text?("6 cards")
  end

  def test_invalid_edits_replace_move_controls_with_guidance
    @app.press("Plan the field trip")
    assert @app.text?("Move to Done")
    @app.fill("Card title", "").fill("Owner", "x" * 41).fill("Notes", "y" * 501).press("Apply")
    assert @app.text?("Give the card a title")
    assert @app.text?("One line, up to 40 characters")
    assert @app.text?("Up to 500 characters")
    assert @app.text?("Apply changes before moving.")
    refute @app.text?("Move to Done")
    @app.press("Cancel")
    assert @app.text?("No unsaved changes")
  end

  def test_protects_unapplied_edits_and_preserves_duplicate_titles_by_identity
    add("Same")
    add("Same")
    @app.press("Same", occurrence: 1).fill("Card title", "Later")
    assert_raises(ArgumentError) { @app.press("Undo") }
    @app.command(:undo)
    assert @app.text?("Later")
    @app.press("Apply")
    assert @app.text?("Later")
    assert_equal 1, @app.texts.count("Same")
    @app.press("Same").fill("Card title", "discard").press("Cancel")
    refute @app.text?("discard")
    assert @app.text?("Same")
  end

  # allium:GPUI/BoardPersistence
  def test_round_trip_and_explicit_discard
    Dir.mktmpdir do |dir|
      path = File.join(dir, "프로젝트 board.json")
      add("Archive artwork")
      assert_empty Dir.children(dir)
      @app.command(:save).reply(:save_path, path)
      assert @app.text?("No unsaved changes")
      assert_equal 7, JSON.parse(File.read(path)).fetch("data").fetch("cards").size
      add("Unsaved task")
      @app.press("Open…").reply(:prompt, 0)
      assert_empty @app.pending_requests
      assert @app.text?("Unsaved task")
      @app.press("Open…").reply(:prompt, 1).reply(:choose_paths, nil)
      assert @app.text?("Unsaved task")
      @app.command(:open).reply(:prompt, 1).reply(:choose_paths, [path])
      refute @app.text?("Unsaved task")
      assert @app.text?("Archive artwork")
      assert_raises(ArgumentError) { @app.press("Undo") }
      add("Backlog item")
      @app.press("Save")
      assert_equal 8, JSON.parse(File.read(path)).fetch("data").fetch("cards").size
    end
  end

  def test_invalid_file_does_not_replace_the_active_project
    Dir.mktmpdir do |dir|
      file = File.join(dir, "valid.json")
      save_as(file)
      add("Preserved")
      bad = File.join(dir, "corrupt.json")
      malformed = JSON.parse(File.read(file))
      cards = malformed.fetch("data").fetch("cards")
      cards[1] = cards.first.dup
      File.write(bad, JSON.generate(malformed))
      @app.press("Open…").reply(:prompt, 1).reply(:choose_paths, [bad])
      assert @app.text?("Cannot open this board")
      assert @app.text?("Preserved")
      @app.press("Save")
      assert_includes File.read(file), "Preserved"
      assert_equal malformed, JSON.parse(File.read(bad))
    end
  end

  def test_external_edits_and_existing_destinations_are_not_overwritten
    Dir.mktmpdir do |dir|
      path = File.join(dir, "my-board.json")
      @app.press("Save").reply(:save_path, nil)
      assert_empty Dir.children(dir)
      save_as(path)
      File.write(path, "unrelated")
      add("Keep this edit")
      @app.press("Save")
      assert @app.text?("File changed. Save as a new file.")
      assert @app.text?("Unsaved changes")
      save_as(path)
      assert_equal "unrelated", File.read(path)
      copy = File.join(dir, "copy.json")
      save_as(copy)
      assert_includes File.read(copy), "Keep this edit"
      assert @app.text?("No unsaved changes")
    end
  end
end
