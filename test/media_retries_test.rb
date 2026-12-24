# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class MediaRetriesTest < Minitest::Test
  def open_app(name)
    @app = GPUI::Testing::Driver.load(File.expand_path("../examples/gpui/#{name}.rb", __dir__))
  end

  def teardown
    @app&.close
  end

  def generations(node = JSON.parse(@app.snapshot))
    own = node["kind"] == "image_cache" ? [node.fetch("generation")] : []
    own + [*node["children"], node["child"]].compact.flat_map { |child| generations(child) }
  end

  def test_independent_retry
    open_app("image_loading")
    @app.press("Finish now")
    before = generations
    assert_equal 4, before.length
    %w[Instant Delayed Failed Missing].each_with_index do |title, i|
      @app.press("Retry #{title}")
      before[i] += 1
      assert_equal before, generations
    end
    assert_equal 2, @app.texts.count("Loading")
    @app.press("Finish now")
    assert_equal 2, @app.texts.count("Unavailable")
  end

  def test_old_deadline_does_not_finish_new_attempt
    open_app("image_loading")
    @app.press("Finish now")
    session = @app.instance_variable_get(:@session)
    now = 0.0
    session.instance_variable_get(:@tasks).instance_variable_set(:@clock, -> { now })
    @app.press("Retry Delayed").press("Retry Failed")
    now = 3.0
    @app.press("Retry Delayed")
    now = 5.0
    session.poll
    @app.refresh
    assert_equal 1, @app.texts.count("Loading")
    assert_equal 2, @app.texts.count("Unavailable")
    now = 8.0
    session.poll
    @app.refresh
    refute @app.text?("Loading")
  end

  def test_quit_menus
    %w[image image_gallery].each do |name|
      open_app(name)
      frame = JSON.parse(@app.snapshot)
      assert_includes frame.fetch("shortcuts"), "cmd-q"
      assert_includes @app.snapshot, '"Quit"'
      desktop = @app.instance_variable_get(:@session).instance_variable_get(:@desktop)
      refute desktop.closed?
      @app.command(:quit)
      assert desktop.closed?
      @app.close
    end
  end
end
