require "gpui"

active = GPUI.state(false)
GPUI.app(theme: :dark, density: :comfortable) do |ui|
  ui.button("Power", appearance: ->(face) {
    face.canvas(width: 48, height: 48) do |c|
      c.circle(24, 24, 20, fill: active.value ? "#29b968" : "#777777")
    end
  }) { active.value = !active.value }
end
