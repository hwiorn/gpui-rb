# frozen_string_literal: true

require "gpui"

# All quotes are deterministic synthetic prices in integer cents. One tick = one simulated minute.
# @type var price: ^(Integer, Integer) -> Integer
price = ->(id, t) do
  phase = id * 0.41
  2200 + (id * 937 + 4789) % 28_000 + (120 * Math.sin(t / 12.0 + phase) +
    60 * Math.cos(t / 3.8 - phase) + 9 * Math.sin(t * 2.2 + phase)).round
end
# @type var symbol: ^(Integer) -> String
symbol = ->(id) { format("SIM%05d", id) }
# @type var money: ^(Integer) -> String
money = ->(cents) { format("$%.2f", cents / 100.0) }
viewport = GPUI::Viewport.new(1220, 760)
tick = GPUI.state(0)
selected = GPUI.state(0)
interval = GPUI.state(1)
candles = GPUI.state(true)
history = 10_000
series = GPUI::ChartViewport.new(count: history)
advance = lambda do
  tick.value += 1
  series.count = history + tick.value / interval.value
end
quantity = GPUI.state("10")
cash = GPUI.state(10_000_000)
message = GPUI.state("No pending orders")
# @type var holdings: Hash[Integer, Integer]
holdings = Hash.new(0)
position_page = GPUI.state(0)
page_size = 3
# @type var fills: Array[String]
fills = []
# @type var timer: GPUI::Task?
timer = nil
quotes = GPUI::TableModel.new(["Ticker", "Last", "1 min"], count: 100_000) do |id|
  now = price.call(id, tick.value)
  diff = now - price.call(id, tick.value - 1)
  [symbol.call(id), money.call(now), format("%+.2f", diff / 100.0)]
end

# @type var order: ^(Integer) -> void
order = ->(side) do
  id = selected.value
  raw = quantity.value
  size = raw.match?(/\A[1-9][0-9]{0,5}\z/) ? raw.to_i : 0
  quote = price.call(id, tick.value)
  cost = size * side * quote
  if size.zero?
    message.value = "Invalid quantity"
  elsif cost > cash.value
    message.value = "Insufficient cash"
  elsif holdings[id] + size * side < 0
    message.value = "Insufficient position"
  else
    cash.value -= cost
    holdings[id] += size * side
    holdings.delete(id) if holdings[id].zero?
    if position_page.value.positive? && position_page.value * page_size >= holdings.size
      position_page.value -= 1
    end
    fills.unshift("T#{tick.value}     #{symbol.call(id)}     #{side.positive? ? 'BUY' : 'SELL'} #{size}     @ #{money.call(quote)}")
    fills.pop if fills.size > 100
    message.value = "Simulated fill · #{symbol.call(id)}"
  end
end

up = "#4CDFB0"
down = "#FF8085"
teal = GPUI.style(color: up)
muted = GPUI.style(color: "#A0B2C9")
field = GPUI.style(background: "#0B111B", color: "#E7EFFB", border: "#394C64", radius: 4)
trade = GPUI.style(width: 105, padding_y: 9, text_align: :center)
default_button = GPUI.style
active = GPUI.style(background: "#164E55", color: up, border: "#338478")
panel = GPUI.style(background: "#141E2D", padding: 12, radius: 6)
theme = GPUI::Theme.new(background: "#0B111B", color: "#E7EFFB",
                        button: GPUI.style(background: "#233146", hover: "#31435D", color: "#E7EFFB", border: "#394C64", padding_x: 10, padding_y: 5))

GPUI.run(title: "Tape / Simulated market", theme: theme, size: viewport.size, density: :compact,
         on_resize: viewport.on_resize) do |ui|
  id = selected.value
  t = tick.value
  last = price.call(id, t)
  change = last - price.call(id, t - 1)
  step = interval.value
  # @type var bars: Array[GPUI::ohlc]
  bars = []
  # @type var volume: Array[GPUI::coord]
  volume = []
  marked = holdings.sum { |key, units| price.call(key, t) * units }
  equity = cash.value + marked
  profit = equity - 10_000_000
  length = series.length
  cursor = series.cursor
  # The viewport counts bars. Historical bars close on whole intervals;
  # only the live window follows the unfinished minute-by-minute quote.
  latest = series.live? ? t : (series.range.end - history) * step
  length.times do |i|
    finish = latest - (length - 1 - i) * step
    opening = price.call(id, finish - step)
    high = low = previous = opening
    total = 0
    # Each interval aggregates the same synthetic one-minute trades and wicks.
    ((finish - step + 1)..finish).each do |minute|
      current = price.call(id, minute)
      high = [high, [current, previous].max + 3 + (minute * 7 + id) % 11].max
      low = [low, [current, previous].min - 3 - (minute * 11 + id) % 13].min
      total += 100 + (minute * 29 + id * 17) % 400
      previous = current
    end
    bars << [opening, high, low, previous]
    volume << total
  end

  highs = bars.map { |bar| candles.value ? bar[1] : bar[3] }
  lows = bars.map { |bar| candles.value ? bar[2] : bar[3] }
  maximum = (highs.max || last).to_f
  minimum = (lows.min || last).to_f
  ui.viewport(viewport, min_width: 1216, min_height: 740) do |page, _width, _height|
    page.column(gap: 10, style: GPUI.style(width: 1216, padding: 14)) do |desk|
      desk.row(gap: 12, style: GPUI.style(align: :center)) do |head|
        head.text("TAPE", size: 21, weight: :bold)
        head.text("PAPER ONLY   /   SYNTHETIC DATA", size: 12, style: teal)
        head.text("Tick #{t}   ·   1 tick = 1 min", style: muted)
        head.button(timer ? "Pause" : "Play") do
          if timer
            timer.cancel
            timer = nil
          else
            timer = GPUI.tasks.every(1) { advance.call }
          end
        end
        head.button("Step") { advance.call }
        head.text("Equity #{money.call(equity)}", size: 16, weight: :bold)
        head.text(format("P&L %+.2f", profit / 100.0), style: GPUI.style(color: profit.negative? ? down : up))
      end

      desk.row(gap: 10) do |body|
        body.column(gap: 8, style: panel.merge(GPUI.style(width: 280))) do |left|
          left.text("WATCHLIST    /    100,000", weight: :bold)
          left.virtual_table(quotes, height: 576, selected: selected, widths: [88, nil, 66],
                             alignments: [:left, :right, :right])
          left.text("↑ ↓ to browse · Home / End", size: 12, style: muted)
        end

        body.column(gap: 9, style: panel.merge(GPUI.style(width: 640))) do |main|
          main.row(gap: 14, style: GPUI.style(align: :baseline)) do |quote|
            quote.text(symbol.call(id), size: 18, weight: :bold)
            quote.text(money.call(last), weight: :bold, size: 32)
            quote.text(format("%+.2f  /  1 min", change / 100.0), style: GPUI.style(color: change.negative? ? down : up))
            quote.text("#{series.live? ? 'Live' : 'History'} · #{length} bars", size: 12, style: muted)
          end
          main.row(gap: 6) do |bar|
            [1, 5, 15].each do |minutes|
              bar.button("#{minutes}m", style: minutes == step ? active : default_button) do
                next if minutes == interval.value

                interval.value = minutes
                series.count = history + tick.value / minutes
                series.live!
              end
            end
            bar.button("Candles", style: candles.value ? active : default_button) { candles.value = true }
            bar.button("Line", style: candles.value ? default_button : active) { candles.value = false }
            bar.button("+", tooltip: "Zoom in") { series.zoom(length / 2) }
            bar.button("-", tooltip: "Zoom out") { series.zoom(length * 2) }
            bar.button("Live", tooltip: "Follow the latest price") { series.live! }
          end
          main.row(gap: 6) do |chart|
            # @type var inspect_price: GPUI::pointer_handler
            inspect_price = ->(event) do
              slot = (event.x - 2) / 540.0
              series.seek((candles.value ? (slot * length).floor : (slot * (length - 1)).round).clamp(0, length - 1))
            end
            # @type var zoom: GPUI::pointer_handler
            zoom = ->(event) do
              series.zoom(event.delta_y.positive? ? length / 2 : length * 2) unless event.delta_y.zero?
            end
            # @type var navigate: GPUI::key_handler
            navigate = ->(event) do
              distance = length / 5
              case event.key
              when "left" then series.pan(-distance)
              when "right" then series.pan(distance)
              when "home" then series.pan(-series.count)
              when "end" then series.live!
              when "up", "+" then series.zoom(length / 2)
              when "down", "-" then series.zoom(length * 2)
              end
            end
            chart.interactive(on_move: inspect_price, on_wheel: zoom, on_key_down: navigate, focus_key: :market,
                              style: GPUI.style(width: 544, height: 310)) do |plot|
              if candles.value
                plot.candlestick_plot(bars, width: 544, height: 310, up:, down:, volume:, grid: "#26384C", cursor: cursor)
              else
                plot.line_plot(bars.map { |bar| bar[3] }, width: 544, height: 310, color: up, grid: "#26384C", cursor: cursor)
              end
            end
            chart.column(style: GPUI.style(height: candles.value ? 248 : 310, justify: :between)) do |axis|
              5.times do |j|
                axis.text(format("%.2f", (maximum - (maximum - minimum) * j / 4.0) / 100.0), size: 12, style: muted)
              end
            end
          end
          main.row(style: GPUI.style(width: 544, justify: :between)) do |axis|
            4.downto(0) do |i|
              offset = ((length - 1) * i / 4.0).round
              axis.text("T#{latest - offset * step}", size: 12, style: muted)
            end
          end
          o, h, l, c = bars.fetch(cursor)
          main.text(format("T%d    O %.2f    H %.2f    L %.2f    C %.2f    Vol %d", latest - (length - 1 - cursor) * step,
                           o / 100.0, h / 100.0, l / 100.0, c / 100.0, volume.fetch(cursor)), style: muted)
          main.text("RECENT FILLS    /    SIMULATED", weight: :bold)
          main.text("No fills this session", style: muted) if fills.empty?
          fills.first(4).each { |fill| main.text(fill, size: 13) }
        end

        body.column(gap: 6, style: panel.merge(GPUI.style(width: 245))) do |ticket|
          ticket.text("ORDER TICKET", weight: :bold)
          ticket.text("#{symbol.call(id)}    /    Market", style: muted)
          ticket.text("Cash", size: 12, style: muted)
          ticket.text(money.call(cash.value), size: 22, weight: :bold)
          ticket.text("Marked #{money.call(marked)}", style: muted)
          ticket.text("Position #{holdings[id]}", weight: :bold)
          ticket.text("Value #{money.call(holdings[id] * last)}", style: muted)
          ticket.text("Quantity  ·  whole units", style: muted)
          ticket.input(quantity, style: field)
          ticket.row(gap: 6) do |sizes|
            [1, 10, 100].each { |units| sizes.button(units.to_s) { quantity.value = units.to_s } }
          end
          amount = quantity.value.match?(/\A[1-9][0-9]{0,5}\z/) ? money.call(quantity.value.to_i * last) : "—"
          ticket.text("Notional #{amount}", size: 13, style: muted)
          ticket.row(gap: 8) do |buttons|
            buttons.button("Buy", style: active.merge(trade)) { order.call(1) }
            buttons.button("Sell", style: trade.merge(GPUI.style(background: "#532835", color: down))) { order.call(-1) }
          end
          ticket.text(message.value, size: 13)
          ticket.text("Open positions   #{holdings.size}", size: 13, weight: :bold)
          if holdings.any?
            index = position_page.value
            pages = (holdings.size + page_size - 1) / page_size
            shortcut = GPUI.style(padding_y: 3)
            ticket.column(gap: 4) do |positions|
              holdings.keys.slice(index * page_size, page_size)&.each do |key|
                positions.button("#{symbol.call(key)}   × #{holdings[key]}", style: shortcut) { selected.value = key }
              end
              if pages > 1
                positions.row(gap: 8, style: GPUI.style(align: :center)) do |pager|
                  pager.button("Prev") { position_page.value = index - 1 } if index.positive?
                  pager.text("#{index + 1} / #{pages}", size: 12, style: muted)
                  pager.button("Next") { position_page.value = index + 1 } if index + 1 < pages
                end
              end
            end
          end
          ticket.text("No broker connection", size: 12, style: muted)
        end
      end
    end
  end
end
