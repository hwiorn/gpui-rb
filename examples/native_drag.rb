# frozen_string_literal: true

require "gpui"

# @type var reviews: GPUI::DragChannel[GPUI::State[Integer]]
reviews = GPUI::DragChannel.new(GPUI::State)
review_count = GPUI.state(0)
# @type var record_review: ^(GPUI::State[Integer]) -> void
record_review = ->(counter) { counter.value += 1 }
# @type var review_style: ^(GPUI::State[Integer]) -> GPUI::Style
review_style = ->(counter) { GPUI.style(background: counter.value.zero? ? "#dce9ff" : "#ccebd3") }
drafts = GPUI.state(false)
export = GPUI.state(false)
# @type var offer_file: ^(GPUI::DragPayload) -> Array[GPUI::DragFile]?
offer_file = lambda do |card|
  [GPUI::DragFile.new(path: File.expand_path(__FILE__))] if export.value && card.data["approved"] == true
end
released = GPUI.state("No release yet")
status = GPUI.state("Drag a card or use a secondary click.")
tile = GPUI.style(width: 156, height: 62, padding: 12, background: "#f1f3f4", radius: 4)
# @type var permit: ^(GPUI::DragPayload) -> bool
permit = ->(item) { item.data["approved"] == true || drafts.value }
# @type var track: ^(GPUI::DragMoveEvent[GPUI::DragPayload]) -> void
track = lambda do |event|
  prefix = permit.call(event.drag) ? "Accepted" : "Drafts are blocked"
  status.value = event.inside? ? "#{prefix} at #{event.x.round}, #{event.y.round}" : "Dragging #{event.dragged_item.data["name"]}"
end
# @type var receive: ^(GPUI::DragPayload) -> void
receive = lambda do |item|
  released.value = "Released: #{item.data["name"]}"
  status.value = "Drop complete"
end

GPUI.run(title: "Release lane", size: [520, 600]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 12)) do |page|
    page.text("Release lane", size: 24, weight: :bold)
    page.text(status.value)
    page.row(gap: 10) do |cards|
      %w[Ready Draft].each do |name|
        files = export.value && name == "Ready" ? offer_file : nil
        item = GPUI::DragPayload.new(kind: "release", data: { "name" => name, "approved" => name == "Ready" })
        preview = GPUI.drag_preview(gap: 3, style: GPUI.style(padding: 8, background: "#f1f3f4")) do |label|
          label.text(name, weight: :bold)
          label.text(permit.call(item) ? "Move to release" : "Drafts blocked", size: 12)
        end
        cards.draggable(item, style: tile, external_drag_payload: files, preview: preview,
                        on_aux_event: ->(e) { status.value = "#{name}: #{e.button} at #{e.x.round}, #{e.y.round}" }) do |card|
          card.text(name, weight: :bold)
        end
      end
    end
    page.div(display: :column, group: "lane", gap: 6, style: GPUI.style(padding: 8)) do |lane|
      lane.text("Drop a card into the box")
      lane.drop_target(payload_kind: "release", on_drop: receive, can_drop: permit, on_drag_move: track, group: "lane",
                       group_drag_over: GPUI.style(border: "#265fa8", border_width: 2),
                       drag_over: GPUI.style(background: "#dce9ff"),
                       style: tile.with(width: 400, border: "#b8bec6")) { |target| target.text(released.value) }
    end
    page.row(gap: 10) do |review|
      visual = GPUI.drag_preview(interactive: true) do |hint|
        hint.interactive(on_wheel: ->(event) { status.value = "Wheel: #{event.delta_y.round}" }) do |surface|
          surface.text("Drag to Review", style: GPUI.style(padding: 8))
        end
      end
      review.draggable(review_count, channel: reviews, preview: visual, style: tile) { |box| box.text("Request review") }
      review.drop_target(channel: reviews, on_drop: record_review, drag_over: review_style,
                         style: tile) { |box| box.text("Review #{review_count.value}") }
    end
    page.button(drafts.value ? "Block drafts" : "Allow drafts") { drafts.value = !drafts.value }
    page.button(export.value ? "Disable export" : "Allow dragging this Ruby file out via Ready") do
      export.value = !export.value
    end
    page.auxiliary(on_aux_click: ->(button) { status.value = "#{button.capitalize} click: file export depends on your platform." }) do |hint|
      hint.text("Secondary click here for file export details.", size: 12)
    end
    page.file_drop(on_drop: ->(paths) { status.value = "Received #{paths.length} paths" },
                   on_file_drop_exit: -> { status.value = "File drag exited" },
                   style: GPUI.style(padding: 10, border: "#b8bec6")) do |area|
      area.text("Drop files here to count them without opening them.")
    end
  end
end
