# frozen_string_literal: true

require "gpui"

source = GPUI.state(0)
subscriber = GPUI.state(0)
listening = GPUI.state(true)
last = source.value
unsubscribe = source.subscribe do |current|
  subscriber.value += (current - last) * 2
  last = current
end

GPUI.run(title: "Counter subscription", size: [430, 230]) do |ui|
  ui.column(gap: 12, style: GPUI.style(padding: 18)) do |page|
    page.text("The subscriber doubles each new increment.")
    page.text("Source: #{source.value}", size: 20)
    page.text("Subscriber: #{subscriber.value}", size: 20)
    page.row(gap: 8) do |actions|
      actions.button("Post +2") { source.value += 2 }
      actions.button("Unsubscribe", disabled: !listening.value) do
        unsubscribe.call
        listening.value = false
      end
    end
    page.text(listening.value ? "Listening" : "Subscription stopped")
  end
end
