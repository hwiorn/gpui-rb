# frozen_string_literal: true

require "gpui"

form = GPUI::Form.new(name: "", email: "")
form[:name].required("Enter a name")
form[:email].validate do |email|
  valid = !email.match?(/[[:space:][:cntrl:]]/) && email.match?(/\A[^@.]+(?:\.[^@.]+)*@[^@.]+(?:\.[^@.]+)+\z/)
  "Use an email like name@example.org" unless valid
end

ready = GPUI.state(false)
submit = -> { form.submit { ready.value = true } }
view = GPUI::Viewport.new(416, 410)
primary = GPUI.style(background: "#265FA8", hover: "#1D4C8D", color: "#FFFFFF", padding_x: 16, padding_y: 9)

GPUI.run(title: "Visitor badge", size: view.size, on_resize: view.on_resize) do |ui|
  ui.viewport(view, min_width: 352, min_height: 410, gap: 18, style: GPUI.style(padding: 24)) do |page, width, _|
    if ready.value
      page.text("Badge ready", size: 23, weight: :bold)
      page.column(gap: 12, style: GPUI.style(background: "#F1F3F4", padding: 18, radius: 4)) do |badge|
        badge.text("VISITOR", size: 12, weight: :bold, style: GPUI.style(color: "#265FA8"))
        line = GPUI.style(width: width - 84, truncate: true)
        badge.text(form[:name].value, size: 26, weight: :bold, style: line)
        badge.text(form[:email].value, style: line)
      end
      page.button("Another badge", style: primary) { form.load(name: "", email: ""); ready.value = false }
    else
      page.text("Visitor badge", size: 23, weight: :bold)
      page.text("Preview only. Nothing is sent or saved.", size: 13)
      input = GPUI.style(width: width - 48)
      page.field("Name", form[:name], placeholder: "Full name", style: input)
      page.field("Work email", form[:email], placeholder: "Email", style: input, on_submit: ->(_email) { submit.call })
      page.row(gap: 10) do |actions|
        actions.button("Create badge", style: primary) { submit.call }
        actions.button("Reset") { form.reset }
      end
    end
  end
end
