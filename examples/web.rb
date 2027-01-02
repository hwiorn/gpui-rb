# frozen_string_literal: true

require "gpui"

address = GPUI.state("https://www.ruby-lang.org/")
note = GPUI.state("")
web = GPUI::WebView.new(address.value, profile: "org.gpui-rb.examples.web", on_navigate: lambda { |url|
  address.value = url
  true
})
show = ->(text, error) { note.value = error || text }

GPUI.run(title: "Web", size: [980, 680]) do |ui|
  ui.row(gap: 8, style: GPUI.style(padding: 8)) do |bar|
    bar.button("Back", disabled: !web.can_go_back?) { web.back }
    bar.button("Forward", disabled: !web.can_go_forward?) { web.forward }
    bar.button(web.loading? ? "Stop" : "Reload") { web.loading? ? web.stop : web.reload }
    bar.input(address, placeholder: "Address")
    bar.button("Go") do
      web.load(address.value)
    rescue ArgumentError => error
      note.value = error.message
    end
    bar.button("Cookies") do
      web.cookies(web.url) { |cookies, error| show.call("Cookies: #{cookies.map(&:name).join(", ")}", error) }
    end
    bar.button("Clear data") { web.clear_data { |error| show.call("Cleared", error) } }
  end
  ui.text([web.title, web.error, note.value].compact.reject(&:empty?).join(" · "))
  ui.web_view(web, width: 960, height: 580)
end
