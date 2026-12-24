# frozen_string_literal: true

require "gpui"

# Exercise both new profiles and frames from older builders without running the event loop.
arrow = GPUI::SpriteAsset.new('<svg viewBox="0 0 24 24"><path d="M0 0L8 4L0 8Z"/></svg>')
frame = JSON.parse(GPUI::Session.new do |ui|
  ui.opacity_sequence(key: "load", values: [0.25, 1, 0.25], duration_ms: 320, repeat: true, easing: :ease_in_out) {}
  ui.spring_phase(key: "fill", stops: [[0, "#f97316"], [224, "#22c55e"], [96, "#a855f7"]], target: 1.5) {}
  ui.sprite(arrow, motion: :rotate, color: "#abcdef", period_ms: 2000, easing: :bounce)
  ui.sprite(arrow, motion: :pulse, color: "#abcdef", period_ms: 1000, easing: :ease_out_quint)
  ui.spring(key: "old", target: 12) {}
  ui.sprite(arrow, motion: :rotate, color: "#abcdef", period_ms: 2000, easing: :bounce, mode: :rerender)
end.snapshot)
validate = ->(data) { GPUI.send(:native_validate, JSON.generate(data)) }
validate.call(frame)
nodes = frame.fetch("children")
legacy = [nodes[0].except("repeat", "easing"), nodes[3].except("easing"), nodes[4]]
validate.call(frame.merge("children" => legacy))

invalid = [
  [0, { "repeat" => 1 }], [0, { "repeat" => nil }], [0, { "easing" => "bounce" }],
  [1, { "target" => -0.1 }], [1, { "target" => 2.1 }], [1, { "stops" => nil }],
  [1, { "stops" => [[0, 0]] }], [1, { "stops" => [[0, 0]] * 34 }],
  [1, { "stops" => [[-1, 0], [1, 0], [2, 0]] }], [1, { "stops" => [[65536, 0], [1, 0], [2, 0]] }],
  [1, { "stops" => [[1, 0x1000000], [1, 0], [2, 0]] }], [1, { "damping" => 0 }],
  [2, { "easing" => "unknown" }], [2, { "mode" => "bogus" }], [3, { "easing" => nil }],
  [4, { "property" => "phase" }], [4, { "stops" => [[0, 0], [1, 0]] }]
]
invalid.each do |index, changes|
  bad = nodes.dup
  bad[index] = nodes[index].merge(changes)
  validate.call(frame.merge("children" => bad))
  abort "Invalid motion accepted: #{index} #{changes.inspect}"
rescue ArgumentError
  next
end
puts "Native motion: two valid frames accepted, #{invalid.size} malformed profiles rejected"
