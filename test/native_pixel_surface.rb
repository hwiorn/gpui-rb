# frozen_string_literal: true

require "gpui"

# The caller preloads the native extension or the in-memory GPUI test driver.
frame = JSON.parse(GPUI::Session.new { |ui| ui.text("NV12") }.snapshot)
surface = { "kind" => "surface", "width" => 2, "height" => 2, "nv12" => "003f7fff7889" }
validate = lambda do |node|
  frame.fetch("children")[0] = node
  GPUI.send(:native_validate, JSON.generate(frame))
end

validate.call(surface)
[
  { "width" => 0, "nv12" => "" }, { "height" => 3, "nv12" => "80" * 9 },
  { "width" => 16_386, "nv12" => "80" * 49_158 }, { "width" => -2 }, { "height" => 2.0 },
  { "nv12" => nil }, { "nv12" => "00" * 5 }, { "nv12" => "00" * 7 },
  { "nv12" => "zz" * 6 }, { "nv12" => "é" * 6 }, { "nv12" => "0" * 11 },
  { "pointer" => 1234 }
].each do |invalid|
  validate.call(surface.merge(invalid))
  abort "invalid surface #{invalid.keys.join(', ')} accepted"
rescue ArgumentError
  # Rejection must occur before a frame can reach the renderer.
end
validate.call(surface.merge("width" => 1920, "height" => 2, "nv12" => "ff" * 5760))
puts "native surfaces accepted and invalid NV12 data rejected"

# A retained frame must be reused by identity, never by a borrowed address.
raw = GPUI::PixelBuffer.new(width: 2, height: 2, nv12: [0, 35, 130, 255, 128, 135].pack("C*"))
expired = nil
borrowed = nil
result = raw.with_native do |buffer|
  borrowed = buffer
  abort "bad frame metadata" unless [buffer.width, buffer.height, buffer.closed?] == [2, 2, false]
  session = GPUI::Session.new { |ui| ui.surface(buffer, size: [8, 4], fit: :cover) }
  node = JSON.parse(session.snapshot).fetch("children").first
  abort "expected opaque frame ID" unless node["native_buffer"].is_a?(Integer) && !node.key?("nv12")
  abort "display size changed" unless node.fetch("size") == [8, 4] && node.fetch("fit") == "cover"
  validate.call(node)
  expired = node
  [node.merge("width" => 4), node.merge("height" => 4), node.merge("native_buffer" => 0),
   node.merge("nv12" => "808080808080"), node.merge("pointer" => 123)].each do |invalid|
    validate.call(invalid)
    abort "invalid retained buffer accepted"
  rescue ArgumentError
    # A frame cannot supply two sources, forge dimensions, or pass an address.
  end
  :ok
ensure
  session&.close
end
abort "wrong native block result" unless result == :ok
abort "borrow escaped" unless borrowed.closed?
begin
  validate.call(expired)
  abort "expired native buffer resolved"
rescue ArgumentError
  # The backing entry was removed on block exit.
end
puts "retained surface identity and lifetime validated"
