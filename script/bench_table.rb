# frozen_string_literal: true

require_relative "../lib/gpui"

# Ruby frame production and range reads only. No native extension, GPU or event loop.
rows = 100_000
updates = 1_000
viewport = 32
reader_calls = 0
patch_bytes = 0
patched_children = 0
tick = GPUI.state(0)
model = GPUI::TableModel.new(["Instrument", "Simulated price"], count: rows) do |index|
  reader_calls += 1
  ["SIM#{index}", (tick.value + index).to_s]
end
session = GPUI::Session.new(density: :compact) do |ui|
  ui.text("Tick #{tick.value}")
  ui.virtual_table(model, height: 768)
end
begin
  snapshot_bytes = session.snapshot.bytesize
  session.start
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  1.upto(updates) do |step|
    tick.value = step
    json = session.poll
    patch = JSON.parse(json).fetch("patch")
    abort "stale frame" unless patch.dig(0, 0) == 0 && patch.dig(0, 1, "content") == "Tick #{step}"
    patched_children += patch.size
    patch_bytes += json.bytesize
    first = step * 997 % (rows - viewport + 1)
    cells = session.rows(0, first, first + viewport)
    abort "stale rows" unless cells.size == viewport && cells.last.last == (step + first + viewport - 1).to_s
  end
  elapsed_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1_000).round(3)
  puts JSON.generate(ruby: RUBY_VERSION, rows:, updates:, viewport:, reader_calls:, patched_children:,
                     snapshot_bytes:, patch_bytes:, elapsed_ms:)
ensure
  session.close
end
