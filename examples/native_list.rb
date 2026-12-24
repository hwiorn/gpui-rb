# frozen_string_literal: true

require "gpui"

feed = GPUI::ListState.new(count: 40, overdraw: 120)
first = feed.focus_handle
feed.splice_focusable(0...1, [first]).with_uniform_item_height(36)
feed.observe_items(0...2)
feed.set_follow_mode(:tail)

GPUI.run(title: "Live activity list", size: [560, 450]) do |ui|
  count = feed.item_count
  top = feed.logical_scroll_top
  viewport = feed.viewport_bounds
  following = feed.is_following_tail
  ui.row(gap: 12, style: GPUI.style(align: :center)) do |bar|
    bar.text("#{count} entries", weight: :bold)
    bar.text(following ? "Following newest" : "Reading history")
    if top && viewport
      bar.text("First row: #{top.item_ix + 1} · Height: #{viewport.height.round} px")
    end
  end
  ui.row(gap: 6) do |bar|
    bar.button("Append five", disabled: count > 99_995) { feed.splice(count...count, 5) }
    bar.button("Follow tail") { feed.set_follow_mode(:tail) }
    bar.button("Pause") { feed.pause_following_tail }
    bar.button("Focus first") do
      feed.set_follow_mode(:normal).scroll_to(0)
      first.focus
    end
    bar.button("Reset") do
      feed.reset(40).splice_focusable(0...1, [first]).with_uniform_item_height(36).scroll_to_end
    end
  end
  ui.list(state: feed, height: 300) do |item, index|
    style = GPUI.style(height: index % 3 == 0 ? 44 : 32, padding_x: 12, align: :center,
                       background: index.even? ? "#f1f3f4" : "#ffffff")
    item.row(gap: 12, style:) do |row|
      row.text("Entry #{index + 1}", weight: :bold)
      row.text("Focused") if index.zero? && first.focused?
      row.text(index % 3 == 0 ? "Batch archived" : "Processed")
    end
  end
  ui.row(gap: 6) do |bar|
    bar.button("Previous page") { feed.scroll_by(-300) }
    bar.button("Next page") { feed.scroll_by(300) }
    bar.button("Remeasure") { feed.remeasure }
    bar.button("Measure all") { feed.measure_all }
    bounds = feed.bounds_for_item(0)
    bar.text("First: #{bounds.height.round} px") if bounds
  end
end
