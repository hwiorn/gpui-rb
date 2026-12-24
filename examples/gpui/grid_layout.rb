# frozen_string_literal: true

require "gpui"

view = GPUI::Viewport.new(500, 500)
GPUI.run(title: "Responsive grid", size: view.size, on_resize: view.on_resize) do |ui|
  width, height = view.size
  compact = width < 400
  panel = GPUI.style(radius: 6, border: "#FFFFFF")
  full_width = GPUI.style(column_start: 1, column_end: -1)
  surface = GPUI.style(width:, height:, background: "#505050")
  ui.grid(columns: compact ? 1 : 5, rows: compact ? 7 : 5, gap: 4, style: surface) do |grid|
    grid.center(style: panel.merge(full_width).merge(GPUI.style(row_start: 1, background: "#FFFFFF"))) do |header|
      header.text("Header — #{width}")
    end

    navigation = GPUI.style(column_start: 1, row_start: 2, row_span: compact ? 1 : 3, background: "#FF6767")
    grid.center(style: panel.merge(navigation)) { |cell| cell.text("Table of contents") }

    article = GPUI.style(column_start: compact ? 1 : 2, column_span: compact ? 1 : 3,
                         row_start: compact ? 3 : 2, row_span: 3, background: "#72DF84")
    grid.center(style: panel.merge(article)) { |cell| cell.text("Content") }

    sidebar = GPUI.style(column_end: -1, row_start: compact ? 6 : 2, row_span: compact ? 1 : 3,
                         background: "#174FC2", color: "#FFFFFF")
    grid.center(style: panel.merge(sidebar)) { |cell| cell.text("AD :(") }

    bottom = GPUI.style(row_start: -2, row_end: -1, background: "#202124", color: "#FFFFFF")
    grid.center(style: panel.merge(full_width).merge(bottom)) { |footer| footer.text("Footer") }
  end
end
