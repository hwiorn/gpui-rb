# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
require_relative "gpui/gpui_native"

paths = Dir[File.join(__dir__, "../../examples/native_*.rb")].sort
abort "expected 13 native programs" unless paths.length == 13

scenes = {}
current = nil
original = GPUI.method(:native_run)
begin
  GPUI.define_singleton_method(:native_run) do |frames|
    raise "expected one window for #{current}" unless frames.size == 1 && !scenes.key?(current)

    painted = JSON.parse(test_draw_windows(frames, %w[cache media].include?(current)))
    raise "blank frame in #{current}" unless painted.size == 1 && painted[0].values.sum.positive?

    scenes[current] = painted.first
  end
  paths.each do |path|
    current = File.basename(path, ".rb").delete_prefix("native_")
    load path, true
    raise "missing frame for #{current}" unless scenes.key?(current)
  end
ensure
  GPUI.define_singleton_method(:native_run, original)
end
puts "Painted #{scenes.size} native examples on GPUI TestPlatform"
