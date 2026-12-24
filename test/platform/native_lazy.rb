# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class NativeLazyPlatformTest < Minitest::Test
  PNG = File.expand_path("../../examples/gpui/media/ridge-00.png", __dir__)

  def test_native_measurement_and_repaint_of_keyed_visuals
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) { |frames| test_keys(frames, %w[tab enter tab]) }
    paints = []
    clicks = []
    GPUI.run do |ui|
      ui.button("Refresh") { clicks << :refresh }
      ui.text("Root label", id: "caption")
      ui.image(PNG, cache: :preview, style: GPUI.style(width: 16, height: 16))
      %i[list uniform_list container_query].each do |kind|
        options = kind == :container_query ? {} : { count: 4 }
        ui.public_send(kind, height: 88, width: 180, **options) do |item, *_|
          paints << kind
          item.row do |row|
            row.text("Caption", id: "caption")
            row.image(PNG, cache: :preview, style: GPUI.style(width: 16, height: 16))
          end
        end
      end
    end
    assert_equal [:refresh], clicks
    %i[list uniform_list container_query].each { |kind| assert_operator paints.count(kind), :>=, 2 }
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end
end
