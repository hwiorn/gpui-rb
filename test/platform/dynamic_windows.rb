# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"
require "minitest/autorun"

class DynamicPlatformTest < Minitest::Test
  def test_new_window_is_opened_by_the_gpui_loop
    opened = []
    GPUI.windows do |app|
      spawn = lambda do
        app.window(title: "Child", on_open: -> { opened << :child }) { |ui| ui.text("Hello") }
      end
      app.window(title: "Owner", on_open: spawn) { |ui| ui.button("Keep") {} }
    end
    assert_equal [:child], opened
  end

  def test_new_window_render_error_reaches_the_caller
    failure = RuntimeError.new("child render failed")
    error = assert_raises(RuntimeError) do
      GPUI.windows do |app|
        spawn = -> { app.window { raise failure } }
        app.window(on_open: spawn) { |ui| ui.button("Keep") {} }
      end
    end
    assert_same failure, error
  end
end
