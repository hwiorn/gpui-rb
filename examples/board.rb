# frozen_string_literal: true

require "gpui"

# An application owns its data and workflow. The controls, history, file format
# and drag routing below are the same ones used by smaller GPUI apps.
lanes = ["Ready", "Doing", "Done"].freeze
# @type var samples: Array[Hash[String, String]]
samples = [
  { "id" => "1", "lane" => "Ready", "title" => "Plan the field trip", "owner" => "Mina", "notes" => "Confirm the route and train times." },
  { "id" => "2", "lane" => "Ready", "title" => "Book the studio", "owner" => "Luis", "notes" => "Allow a full day for portraits." },
  { "id" => "3", "lane" => "Doing", "title" => "Review the cover", "owner" => "Ada", "notes" => "Check type at print size." },
  { "id" => "4", "lane" => "Doing", "title" => "Edit interviews", "owner" => "Mina", "notes" => "Collect the final captions." },
  { "id" => "5", "lane" => "Done", "title" => "Map the chapters", "owner" => "Luis", "notes" => "12 short essays." },
  { "id" => "6", "lane" => "Done", "title" => "Select paper", "owner" => "Ada", "notes" => "Uncoated, warm white." }
]
cards = GPUI::History.new(samples, limit: 50)
query = GPUI.state("")
editing = GPUI.state("")
pending = GPUI.state(false)
status = GPUI.state("Drag a card to a column, or open it to move it.")
filename = GPUI.state("Untitled")
# @type var store: GPUI::JsonStore?
store = nil
format_id = "gpui.board"
limit = 300
form = GPUI::Form.new(title: "", owner: "", notes: "")
form[:title].required("Give the card a title").validate do |text|
  "One line, up to 80 characters" if text.length > 80 || text.match?(/[[:cntrl:]]/)
end
form[:owner].validate { |text| "One line, up to 40 characters" if text.length > 40 || text.match?(/[[:cntrl:]]/) }
form[:notes].validate { |text| "Up to 500 characters" if text.length > 500 || text.include?("\0") }
locked = GPUI.computed { pending.value || !editing.value.empty? }

# Opening untrusted JSON cannot install arbitrary Ruby objects or change paths.
# Validate every record before replacing the current history or file handle.
# @type var read_cards: ^(GPUI::JsonStore) -> Array[Hash[String, String]]
read_cards = lambda do |source|
  data = source.read
  records = data.fetch("cards")
  raise ArgumentError unless data.size == 1 && records.is_a?(Array) && records.size <= limit

  # @type var result: Array[Hash[String, String]]
  result = []
  records.each do |record|
    raise ArgumentError unless record.is_a?(Hash) && record.size == 5

    id = record.fetch("id")
    lane = record.fetch("lane")
    title = record.fetch("title")
    owner = record.fetch("owner")
    notes = record.fetch("notes")
    raise ArgumentError unless id.is_a?(String) && id.match?(/\A[1-9][0-9]{0,8}\z/)
    raise ArgumentError unless lane.is_a?(String) && lanes.include?(lane)
    raise ArgumentError unless title.is_a?(String) && owner.is_a?(String) && notes.is_a?(String)

    form.load(title: title, owner: owner, notes: notes)
    raise ArgumentError unless form.valid?
    result << { "id" => id, "lane" => lane, "title" => title, "owner" => owner, "notes" => notes }
  end
  raise ArgumentError unless result.uniq { |card| card.fetch("id") }.size == result.size
  result
end

choose = lambda do
  pending.value = true
  GPUI.desktop.choose_paths(prompt: "Open board") do |paths|
    pending.value = false
    if paths && paths.size == 1
      begin
        candidate = GPUI::JsonStore.new(paths.fetch(0), format: format_id)
        loaded = read_cards.call(candidate)
        cards.reset(loaded)
        store = candidate
        filename.value = File.basename(candidate.path)
        query.value = ""
        status.value = "Board opened"
      rescue ArgumentError, KeyError, IOError, SystemCallError, EncodingError
        status.value = "Cannot open this board"
      end
    else
      status.value = "Open cancelled"
    end
  end
end
open_board = lambda do
  next if locked.value

  if cards.dirty?
    pending.value = true
    GPUI.desktop.prompt("Discard changes if another board opens?", buttons: ["Cancel", "Open"], level: :warning) do |choice|
      pending.value = false
      choose.call if choice == 1
    end
  else
    choose.call
  end
end

# @type var write: ^(GPUI::JsonStore) -> void
write = lambda do |destination|
  destination.write("cards" => cards.value)
  store = destination
  filename.value = File.basename(destination.path)
  cards.save
  status.value = "Saved locally"
rescue GPUI::JsonStore::Conflict
  status.value = "File changed. Save as a new file."
rescue ArgumentError, IOError, SystemCallError, EncodingError
  status.value = "Cannot save this board"
end
save_as = lambda do
  next if locked.value

  pending.value = true
  GPUI.desktop.save_path(directory: ".", name: "board.json") do |path|
    pending.value = false
    if path
      write.call(GPUI::JsonStore.new(path, format: format_id))
    else
      status.value = "Save cancelled"
    end
  end
end

new_card = lambda do
  next if locked.value || cards.value.size >= limit

  form.load(title: "", owner: "", notes: "")
  editing.value = "new"
end
apply = lambda do
  next if pending.value || editing.value.empty?

  form.submit do |values|
    id = editing.value
    fields = { "title" => values.fetch(:title), "owner" => values.fetch(:owner), "notes" => values.fetch(:notes) }
    if id == "new"
      used = cards.value.map { |card| card.fetch("id") }
      key = (1..(limit + 1)).find { |i| !used.include?(i.to_s) }
      cards.commit(cards.value + [fields.merge("id" => key.to_s, "lane" => lanes.first.to_s)])
      query.value = ""
    else
      cards.commit(cards.value.map { |card| card.fetch("id") == id ? card.merge(fields) : card })
    end
    editing.value = ""
    status.value = "Card updated"
  end
end
# @type var move: ^(String, String) -> void
move = lambda do |id, lane|
  next if pending.value || !lanes.include?(lane)

  updated = cards.value.map { |card| card.fetch("id") == id ? card.merge("lane" => lane) : card }
  if cards.commit(updated)
    editing.value = ""
    status.value = "Moved to #{lane}"
  end
end

commands = GPUI::Commands.new
commands.register(:new_card, shortcut: "cmd-n") { new_card.call }
commands.register(:open, shortcut: "cmd-o") { open_board.call }
commands.register(:save, shortcut: "cmd-s") do
  next if locked.value

  destination = store
  destination ? write.call(destination) : save_as.call
end
commands.register(:save_as, shortcut: "cmd-shift-s") { save_as.call }
commands.register(:undo, shortcut: "cmd-z") { status.value = "Undone" if !locked.value && cards.undo }
commands.register(:redo, shortcut: "cmd-shift-z") { status.value = "Redone" if !locked.value && cards.redo }

view = GPUI::Viewport.new(1180, 738)
theme = GPUI::Theme.new(background: "#F6F6F3", color: "#182726",
                        button: GPUI.style(background: "#FFFFFF", border: "#CBD3CE", hover: "#E8F0EC",
                                           color: "#213C37", radius: 6, padding_x: 12, padding_y: 7))
primary = GPUI.style(background: "#12664F", border: "#12664F", hover: "#0B503E", color: "#FFFFFF")
muted = GPUI.style(color: "#506661")
heading = GPUI.style(align: :center)
lane_ink = ["#745722", "#2B518E", "#12664F"]
lane_fill = ["#F0EADB", "#E4EAF3", "#DFECE5"]

GPUI.run(title: "Fieldwork / Board", size: view.size, on_resize: view.on_resize, commands: commands, theme: theme) do |ui|
  all = cards.value
  term = query.value.strip.downcase
  visible = term.empty? ? all : all.select { |card| card.values_at("title", "owner", "notes").join(" ").downcase.include?(term) }
  label = term.empty? ? "#{all.size} cards" : "#{visible.size} of #{all.size} cards"
  current = editing.value
  busy = locked.value
  ui.viewport(view, min_width: current.empty? ? 928 : 1140, min_height: 666, gap: 16,
              style: GPUI.style(padding: 24)) do |page, width, height|
    page.row(gap: 12, style: GPUI.style(width: width - 48, align: :center, justify: :between)) do |header|
      header.row(gap: 14, style: heading) do |title|
        title.text("Fieldwork", size: 24, weight: :bold)
        title.text(filename.value, size: 13, style: muted.merge(GPUI.style(width: 150, truncate: true)))
      end
      header.row(gap: 8) do |tools|
        tools.button("Open…", disabled: busy) { open_board.call }
        tools.button("Save", disabled: busy) { commands.dispatch(:save) }
        tools.button("Save as…", disabled: busy) { save_as.call }
        tools.button("New card", style: primary, disabled: busy || all.size >= limit) { new_card.call }
      end
    end
    page.row(gap: 12, style: heading) do |bar|
      bar.input(query, placeholder: "Filter cards", style: GPUI.style(width: 246))
      bar.button("Clear", disabled: query.value.empty?) { query.value = "" }
      bar.text(label, style: muted)
      bar.button("Undo", disabled: busy || !cards.undo?) { commands.dispatch(:undo) }
      bar.button("Redo", disabled: busy || !cards.redo?) { commands.dispatch(:redo) }
      bar.text(cards.dirty? || (!current.empty? && form.dirty?) ? "Unsaved changes" : "No unsaved changes", style: muted)
    end
    column_width = (width - 48 - 28 - (current.empty? ? 0 : 314)) / 3
    page.row(gap: 14) do |body|
      lanes.each_with_index do |lane, index|
        items = visible.select { |item| item.fetch("lane") == lane }
        space = GPUI.style(width: column_width, height: height - 212, padding: 12, radius: 9,
                           background: lane_fill.fetch(index))
        body.drop_target(style: space, on_drop: ->(id) { move.call(id, lane) unless locked.value }) do |target|
          target.text("#{lane} · #{items.size}", size: 16, weight: :bold,
                      style: GPUI.style(color: lane_ink.fetch(index), padding_y: 6))
          target.scroll(height: height - 282, width: column_width - 24, gap: 10) do |list|
            list.text("No cards", style: muted) if items.empty?
            items.each do |card|
              id = card.fetch("id")
              title = card.fetch("title")
              owner = card.fetch("owner")
              note = card.fetch("notes").gsub(/[[:space:]]+/, " ")
              list.draggable(id, style: GPUI.style(width: column_width - 26, padding: 13, background: "#FFFFFF", radius: 7)) do |tile|
                line = GPUI.style(width: column_width - 52, truncate: true)
                tile.text("##{id}    /    #{owner.empty? ? 'Unassigned' : owner}", size: 12, style: line.merge(muted))
                tile.button(title, disabled: busy, tooltip: title,
                            style: line.merge(GPUI.style(color: "#152E29", background: "#FFFFFF", border_width: 0,
                                                          padding_x: 0, padding_y: 9))) do
                  editing.value = id
                  form.load(title: title, owner: owner, notes: card.fetch("notes"))
                end
                tile.text(note, size: 13, style: line.merge(muted)) unless note.empty?
              end
            end
          end
        end
      end

      unless current.empty?
        item = all.find { |card| card.fetch("id") == current }
        body.column(gap: 12, style: GPUI.style(width: 300, padding: 16, background: "#FFFFFF", radius: 9)) do |panel|
          panel.text(item ? "Edit card ##{current}" : "New card", size: 19, weight: :bold)
          field = GPUI.style(width: 268)
          panel.field("Title", form[:title], placeholder: "Card title", style: field, read_only: pending.value)
          panel.field("Assigned to", form[:owner], placeholder: "Owner", style: field, read_only: pending.value,
                      on_submit: ->(_) { apply.call })
          panel.field("Description", form[:notes], placeholder: "Notes", style: field, read_only: pending.value,
                      multiline: true, visible_lines: 3, wrap: true)
          panel.row(gap: 6) do |actions|
            actions.button(item ? "Apply" : "Add card", style: primary, disabled: pending.value) { apply.call }
            actions.button("Cancel", disabled: pending.value) { editing.value = "" }
            if item
              actions.button("Delete", disabled: pending.value, style: GPUI.style(color: "#942E2F")) do
                pending.value = true
                GPUI.desktop.prompt("Delete this card?", detail: "Undo restores the card.",
                                    buttons: ["Cancel", "Delete"], level: :warning) do |choice|
                  pending.value = false
                  if choice == 1
                    cards.commit(cards.value.reject { |card| card.fetch("id") == current })
                    editing.value = ""
                    status.value = "Card deleted"
                  end
                end
              end
            end
          end
          if item && form.dirty?
            panel.text("Apply changes before moving.", size: 13, style: muted)
          elsif item
            lanes.each do |lane|
              next if lane == item.fetch("lane")

              panel.button("Move to #{lane}", disabled: pending.value) { move.call(current, lane) }
            end
          end
        end
      end
    end
    page.text(status.value, size: 13, style: muted)
  end
end
