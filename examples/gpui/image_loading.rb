# frozen_string_literal: true

require "gpui"

art = File.join(File.dirname(__FILE__), "media")
titles = ["Instant", "Delayed", "Failed", "Missing"]
files = ["ridge-01.png", "ridge-02.png", "sail-0.svg", "missing.png"]
caches = titles.map { GPUI::GalleryCache.new(capacity: 1) }
generations = titles.map { GPUI.state(0) }
loading = titles.map { GPUI.state(false) }
# @type var timers: Hash[Integer, GPUI::Task]
timers = {}

# @type var retry_slot: ^(Integer) -> void
retry_slot = lambda do |i|
  caches.fetch(i).clear
  generation = generations.fetch(i)
  generation.value += 1
  next unless i == 1 || i == 2

  timers.delete(i)&.cancel
  ticket = generation.value
  loading.fetch(i).value = true
  timers[i] = GPUI.tasks.after(5) do
    if generation.value == ticket
      loading.fetch(i).value = false
      timers.delete(i)
    end
  end
end
retry_all = -> { titles.each_index { |i| retry_slot.call(i) } }

GPUI.run(title: "Local image loading", size: [620, 300], on_open: retry_all) do |ui|
  ui.center(gap: 18) do |page|
    page.row(gap: 10) do |row|
      titles.each_with_index do |title, i|
        row.center(gap: 8, style: GPUI.style(width: 138)) do |slot|
          slot.text(title, weight: :bold)
          slot.image_cache(title, generation: generations.fetch(i).value) do |area|
            if loading.fetch(i).value
              area.center(style: GPUI.style(width: 96, height: 60, background: "#F1F3F4")) do |p|
                p.opacity_sequence(key: "loading-#{i}-#{generations.fetch(i).value}", values: [0.4, 1.0, 0.4],
                                   duration_ms: 1200, repeat: true, easing: :ease_in_out) { |label| label.text("Loading") }
              end
            else
              begin
                photo = caches.fetch(i).fetch(File.join(art, files.fetch(i)))
                area.gallery_image(photo, style: GPUI.style(width: 96, height: 60))
              rescue ArgumentError, SystemCallError
                area.center(style: GPUI.style(width: 96, height: 60, border: "#B8BEC6")) do |fallback|
                  fallback.text("Unavailable", size: 12)
                end
              end
            end
          end
          slot.button("Retry #{title}") { retry_slot.call(i) }
        end
      end
    end
    page.row(gap: 12) do |actions|
      actions.button("Finish now", disabled: loading.none?(&:value)) do
        timers.each_value(&:cancel)
        timers.clear
        loading.each { |state| state.value = false }
      end
      actions.button("Retry") { retry_all.call }
    end
  end
end
