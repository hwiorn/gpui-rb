# frozen_string_literal: true

require "gpui"

products = ["Desk lamp", "Cable tray", "Book stand", "Felt pad", "USB hub"]
# @type var records: Array[GPUI::DataGrid::row]
records = Array.new(100_000) do |i|
  [format("INV-%06d", i + 1), products.fetch(i % products.size), format("A%02d", i % 40),
   (i * 17) % 230, 300 + i % 7000]
end

grid = GPUI::DataGrid.new(["SKU", "Product", "Bin", "Stock", "Unit price"], rows: records) do |column, value|
  column == 4 ? format("$%.2f", value.to_f / 100) : value.to_s
end
query = GPUI.state("")
draft = GPUI.state("")
editing = GPUI.state("")
message = GPUI.state("")
creating = GPUI.state(false)
product = GPUI.state("")
next_number = GPUI.state(records.size + 1)
deleting = GPUI.state("")
accent = GPUI.style(background: "#265fa8", color: "#ffffff", padding: 6, text_align: :center)
card = GPUI.style(background: "#f1f3f4", padding: 12, radius: 4, width: 258)
begin_edit = ->(sku, stock) do
  creating.value = false
  deleting.value = ""
  editing.value = sku.to_s
  draft.value = stock.to_s
  message.value = ""
end

view = GPUI::Viewport.new(1080, 680)
GPUI.run(title: "Inventory · North warehouse", size: view.size, on_resize: view.on_resize, density: :compact) do |ui|
  ui.viewport(view, min_width: 740, min_height: 460, gap: 12, style: GPUI.style(padding: 12)) do |page, width, height|
    compact = width < 960
    panel_width = compact ? 200 : 258
    rows_height = ((height - 220) / 24).clamp(1, 340) * 24
    page.text("Warehouse inventory", size: 24, weight: :bold)
    page.row(gap: 12) do |tools|
      tools.input(query, placeholder: "Find SKU, product or bin", style: GPUI.style(width: compact ? 265 : 360),
                  on_change: ->(text) { grid.search(text) })
      tools.button("New product", style: accent) do
        product.value = ""
        creating.value = true
        editing.value = deleting.value = ""
      end
      tools.button("Reset") do
        creating.value = false
        deleting.value = ""
        query.value = ""
        grid.reset
        editing.value = ""
        message.value = ""
      end
      tools.text("#{grid.count} of #{grid.total} records", weight: :bold)
    end

    page.row(gap: 12) do |body|
      body.column(gap: 6, style: GPUI.style(width: width - panel_width - 36)) do |list|
        list.text("Click to sort · Click again to reverse · Earlier columns break ties", size: compact ? 12 : 14)
        list.data_grid(grid, height: rows_height, widths: compact ? [116, nil, 60, 76, 104] : [144, nil, 96, 96, 125],
                       alignments: [:left, :left, :center, :right, :right], focus_key: :inventory) do |record|
          begin_edit.call(record.fetch(0), record.fetch(3))
        end
      end

      body.column(gap: 6, style: card.merge(GPUI.style(width: panel_width))) do |details|
        if creating.value
          new_sku = format("INV-%06d", next_number.value)
          details.text("New product", weight: :bold)
          details.text(new_sku, size: 18, weight: :bold)
          details.input(product, placeholder: "Product name")
          details.text("Bin A01 · 0 units · $0.00", size: 12)
          details.button("Add product", style: accent, disabled: product.value.strip.empty?) do
            next unless creating.value && !product.value.strip.empty?

            grid.apply(insert: [[new_sku, product.value.strip, "A01", 0, 0]])
            next_number.value += 1
            creating.value = false
            query.value = ""
            grid.search("")
            grid.select(new_sku)
          end
          details.button("Cancel") { creating.value = false }
        elsif (row = grid.selected)
          details.text("Selected item", weight: :bold)
          sku = row.fetch(0).to_s
          stock = row.fetch(3)
          details.text(sku, size: 18, weight: :bold)
          details.text("#{row.fetch(1)} · Bin #{row.fetch(2)}")
          details.text("In stock: #{stock}")
          if deleting.value == sku
            revision = grid.revision
            details.text("Remove this item?")
            details.button("Confirm delete", style: GPUI.style(color: "#942321")) do
              next unless deleting.value == sku && grid.selected_key == sku

              grid.apply(delete: [sku], revision:)
              deleting.value = ""
            end
            details.button("Cancel") { deleting.value = "" }
          elsif editing.value == sku
            details.text("New stock quantity", weight: :bold)
            details.input(draft, placeholder: "0 to 99999")
            details.button("Save stock", style: accent) do
              if grid.selected_key == sku && /\A[0-9]{1,5}\z/.match?(draft.value)
                updated = row.dup
                updated[3] = draft.value.to_i
                grid.update(updated)
                message.value = "Saved #{sku}"
              else
                message.value = "Enter 0 to 99999"
              end
            end
            details.text(message.value) unless message.value.empty?
            details.button("Cancel") { editing.value = "" }
          else
            details.button("Edit stock", style: accent) { begin_edit.call(sku, stock) }
            details.button("Delete") { deleting.value = sku }
          end
        else
          details.text("Try a different search.")
        end
      end
    end
    page.text("In-memory sample · Changes last until you close this window.")
  end
end
