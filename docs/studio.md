# From a utility to a workspace

The same typed `GPUI::Builder` renders every example. Keep state outside the
render block. A button block runs on activation; an input callback receives
the updated value. A nested builder has the same completions as the root.
The gem includes the example sources and RBS. Generated projects already
select the matching checkout or installed signatures in their Steepfile.

```sh
gpui templates
gpui new desk --template market
gpui inspect desk/app.rb
```

Use `gpui run desk/app.rb` when you want a window. There is no app install
step. From a source checkout use `bin/gpui` in place of `gpui`; see the
[CLI guide](../CLI.md) for the one-time native build and optional Steep checks.

## Start small

```ruby
require "gpui"

GPUI.app { |ui| ui.text("Hello, Ruby!") }
```

For reactive controls see [counter](../examples/counter.rb) and the
[calculator](../examples/calculator.rb). [Orbit](../examples/retro.rb)
changes the keypad, display and tape without changing how the buttons are
activated. Press Tab to focus the display for numeric shortcuts. The
calculators use floating-point arithmetic, not accounting precision.

Use `GPUI.style(padding_x: 12, padding_y: 6, text_align: :center)` for a
compact key. Axis padding overrides general padding. Use `truncate: true`
with a constrained width for a single-line ellipsis; keep the full label
and provide a tooltip. A custom button face controls its own children.

## Add a form

```ruby
require "gpui"

form = GPUI::Form.new(name: "")
form[:name].required("Enter your name")
greeting = GPUI.state("")

GPUI.app do |ui|
  ui.field("Name", form[:name], placeholder: "Full name")
  ui.button("Greet") { form.submit { |values| greeting.value = "Hi, #{values.fetch(:name)}" } }
  ui.text(greeting.value)
end
```

The builder stays explicit: type `ui.` to discover controls, or
`form[:name].` for the methods of a `GPUI::Field`. Field names are looked up
at runtime. The field is a string state and works with ordinary `ui.input`
when you want to lay out the label and error yourself. `validate` takes the
current string and returns nil or an error message. See [visitor
badges](../examples/intake.rb) for a local format check, not email delivery
or a full address validator.

`ui.field` shows its hint until an edit or a submit reveals an error.
`form.submit` returns false for invalid input. A successful block receives
a frozen hash and makes the submitted values the new reset point.
`form.reset` discards subsequent edits. `form.load(name: "Ada")` replaces
the entire baseline; supply all declared keys, never a partial update.

## Pick a date

[Booking](../examples/booking.rb) uses a bounded calendar with a separate
time choice. Choose **29** in February 2028, then **14:00** and **Confirm
booking**. This example does not contact a service or convert time zones.

```ruby
date = GPUI::Calendar.new("2028-02-28", min: "2028-02-01", max: "2028-04-30")
GPUI.app { |ui| ui.date_picker(date) { |iso| puts iso } }
```

Use canonical Gregorian dates from 0001-01-01 to 9999-12-31.
`date.move(1)` browses the next month without changing `date.value`.
`date.month` returns the visible YYYY-MM. `date.select("2028-03-15")`
shows and selects that date. The optional picker block runs only when the
user changes the selection. Invalid or out-of-range dates raise rather
than silently rolling over.

Use `day_style:` to mark dates without replacing selection or navigation.
The callback sees an immutable `Calendar::Day` with `date`, `selected` and
`enabled`. Return a style to override just those properties, or nil for the
default appearance. Styling a disabled date never enables it.

```ruby
GPUI.app do |ui|
  ui.date_picker(date, day_style: ->(day) {
    GPUI.style(border: "#265fa8", radius: 0) if day.date == "2028-02-29"
  })
end
```

## Keep layout and screen state explicit

```ruby
require "gpui"

size = GPUI::Viewport.new(840, 560)
pages = GPUI::Navigation.new(:inbox, routes: [:inbox, :detail])
GPUI.run(size: size.size, on_resize: size.on_resize) do |ui|
  revision = pages.revision
  ui.viewport(size, min_width: 360, min_height: 240, gap: 8) do |panel, width, height|
    panel.text("#{width} × #{height}")
    if pages.current == :inbox
      panel.button("Open") { pages.push(:detail, revision: revision) }
    else
      panel.button("Back") { pages.back(revision: revision) }
    end
  end
end
```

The viewport block receives a builder and the full content width and height
in logical pixels, before padding. Below the minimum, the surface scrolls on
both axes. Create one viewport per window. A navigation transition with an
old revision returns false; pushing a new route drops forward history.
[Daybook](../examples/planner.rb) uses these guards for creating, editing,
completing, filtering and deleting tasks. It is a mobile-style desktop
layout, not an Android or iOS target. Its data is in memory.

## Work with real records

```ruby
require "gpui"

grid = GPUI::DataGrid.new(["SKU", "Stock"], rows: [["A", 2], ["B", 11]])
query = GPUI.state("")
GPUI.run do |ui|
  ui.input(query, placeholder: "Filter", on_change: ->(text) { grid.search(text) })
  ui.data_grid(grid, widths: [nil, 90], alignments: [:left, :right]) do |row|
    puts row.first
  end
end
```

[Inventory](../examples/inventory.rb) uses 100,000 synthetic records.
Headers sort by the clicked column, then previous columns to break ties.
Click the primary again to reverse. In code, use `sort_by(1, direction: :desc)`
and `sort_by(0, append: true)`. Arrow keys change selection; click or
Enter/Space activates the record. Columns and row indexes are zero-based.
The key column (default 0) must contain unique integers or nonempty strings.
`update` accepts a whole row with an existing key, `replace` validates a new
set before swapping it in, and `selected` returns a frozen row or nil.
A hidden selection returns when the filter clears unless another row was
chosen. Search matches raw cells, not the formatter's output.

The grid stores the entire data set, caches order and normalized text,
and formats requested rows only. Search and sort are synchronous. For
externally paged data use `TableModel` and `virtual_table` instead.
Use `show_header: false` if supplying your own column controls.

**New product** creates an in-memory SKU; **Delete** asks for confirmation.
For a feed or a bulk edit, save `revision` before preparing a change set:

```ruby
revision = grid.revision
applied = grid.apply(insert: [["C", 7]], update: [["A", 3]], delete: ["B"], revision: revision)
```

A stale revision or empty batch returns false. Changing the filter or
ordering also changes the revision. A key must appear at most once in
the entire batch. Invalid rows, existing insert keys and unknown update
or delete keys raise before publishing any changes. A valid batch rebuilds
the ordered, filtered view once; it does not issue one refresh per row.

## Label a drawing

```ruby
GPUI.app do |ui|
  ui.canvas(width: 200, height: 50) do |pen|
    pen.rect(0, 0, 200, 50, fill: "#f1f3f4")
    pen.text(8, 12, "Build · 24 hours", size: 16, color: "#202124")
  end
end
```

Text uses local top-left coordinates, follows drawing order and clips
to the canvas. Supply one UTF-8 line of 1–4,096 bytes, without controls,
at 1–256 px (default 14). [Project hours](../examples/labels.rb) pairs
the selected bar with a separate text readout and keyboard navigation.

## Coordinate a desktop application

- [Tape](../examples/market.rb) links a virtual watchlist, selected symbol,
  timed updates, 1/5/15-minute intervals, orders, holdings and marked equity.
  Open positions are shown three at a time. Use **Next** and **Prev** to
  browse the entire portfolio and choose a symbol to view its chart.
  All quotes and fills are simulated locally. No accounts, network or broker.
  `line_plot` takes 2–4,096 finite samples. `candlestick_plot` takes 1–1,024
  [open, high, low, close] rows with optional matching nonnegative volumes.
  Supply a zero-based `cursor:` for the crosshair. Both use the normal canvas.
  In Tape, zoom with the wheel or **+** and **-**. Tab to the plot and use
  Left/Right to pan, Home for the oldest window, End or **Live** to follow
  new ticks. Switching intervals returns to live. Historical bars use whole
  intervals and do not change the quote used for a new fill.
  For your own series, use `view = GPUI::ChartViewport.new(count: 300)`
  then `view.pan(-15).zoom(30)`. Read samples with `values[view.range]`;
  `view.cursor` is relative to that slice. Update `view.count` as samples
  arrive. Call `view.live!` to return to the newest point. Counts and
  lengths must be positive. The default length is 60, bounded by 15–120
  and the available sample count.
- [Nightshift](../examples/studio.rb) keeps up to five independent documents.
  Search is literal and case-sensitive; ranges count grapheme clusters, not
  bytes. `find_next` wraps and reselects even a single match. A miss clears
  the previous match. `search_revision` advances on searches, not redraws.
  `find_previous` searches backward and wraps. Type `2:3` into **Line:Column**
  and press **Go**, or use `doc.go_to(line: 2, column: 3)`. Both coordinates
  start at 1. Column 1 is the start of the line, including an empty one.
  The jump produces an empty selection and a new selection revision, not
  an undo step. An invalid position leaves the old selection intact.
  Changes to wrapping, line numbers or visible rows preserve the caret,
  selection and history. Edits, replacements and keyboard undo/redo share
  a 100-step history per document. Use `multiline: true` for
  `visible_lines: 1..100` and `line_numbers: true`. Highlighting is limited
  to 256 KiB and 4,096 spans. The example's highlighter is not a parser.
- **Save is a memory checkpoint.** Import reads one explicitly selected
  regular UTF-8 text file (up to 1 MiB, no NUL). `Document.import(path:)`
  requires safe no-follow and nonblocking open flags. Export copy writes
  only a new file, never replaces an existing path, and does not reset
  the dirty flag. Closing a changed tab prompts inside the app. Export any
  work you want to keep before closing the window.

## Save a board

`gpui new team --template board` gives you [Fieldwork](../examples/board.rb).
Choose **New card**, enter a title and choose **Add card**. Drag a card
between lanes, or open its title and choose **Move to Doing**. Apply or
cancel draft edits before moving. The filter searches titles, owners and
descriptions. The example holds up to 300 cards, with 80 characters for a
title, 40 for an owner and 500 for notes. The most recent 50 changes can
be undone. In the macOS template, use Cmd+N/O/S for new card, open and save;
Cmd+Shift+S for Save as…, Cmd+Z and Cmd+Shift+Z for undo/redo. Focused text
inputs have their own edit history.

**Save writes a local file in this template.** First save and Save as…
need a new path. Opening another project prompts if there are unsaved
changes; cancelling or opening a malformed file preserves the active
project. Save before closing the window: the example has no autosave or
window-close guard.

For your own app, separate the edit history from the file handle:

```ruby
require "gpui"

# @type var save_notes: ^(String) -> void
save_notes = lambda do |path|
  notes = GPUI::History.new(["Draft"], limit: 50)
  project = GPUI::JsonStore.new(path, format: "notes")
  notes.commit(["Draft", "Check proofs"], revision: notes.revision)
  project.write("notes" => notes.value)
  notes.save
end
```

`commit` rejects stale revisions and unchanged values; editing after
`undo` clears the redo branch. `History#save` only records which snapshot
is clean, so call it **after** a successful write. To open a different
project, read it with a fresh store, check your application's schema,
then call `history.reset(validated_value)` and keep the new store.

Constructing a store does not touch the filesystem. `write` accepts a
JSON object with string keys and writes a UTF-8 envelope with `format`,
`version: 1` and `data`. `read` returns the data object. The default cap is
1 MiB including the envelope. Choose a trusted local directory supporting
hard links, advisory locking and same-directory rename. The first write
refuses an existing path. A store that read or wrote the current revision
can replace it, checking the file identity and content under a nonblocking
lock. A `GPUI::JsonStore::Conflict` should leave edits dirty: reopen the
file or choose a **new** path. Locks coordinate cooperating writers, not
arbitrary concurrent filesystem changes. I/O is synchronous; keep files
small and handle format, I/O and system errors in your UI.

## Exercise an app without opening a window

Run from a generated inventory project:

```ruby
require "gpui/testing"

app = GPUI::Testing::Driver.load("app.rb")
begin
  app.press("Stock").fill("Find SKU, product or bin", "INV-100000")
  app.activate_row(0).fill("0 to 99999", "17").press("Save stock")
  raise "stock did not update" unless app.text?("In stock: 17")
ensure
  app.close
end
```

Only load trusted Ruby declaring one `GPUI.run` or `GPUI.app` window. This
is not a sandbox. The driver routes callbacks through a Ruby session.
`press` uses an exact label; duplicate labels require a zero-based
`occurrence:`. `fill` and `submit` use the input placeholder. `select_row`
changes selection without activation. `command(:save)` dispatches a
registered command, not a key combination. `resize` exercises the window
callback. Use `snapshot` for JSON. The driver does not draw pixels, deliver
OS requests, tick timers or emulate IME input.

For a generated market app, try
`app.pointer(:wheel, x: 170, y: 80, delta_y: 1).key(:key_down, "left")`.
Both methods use the current interactive surface index (`surface: 0` by
default), not a cached callback. Coordinates are local logical pixels.
Use `:press`, `:release`, `:move` or `:wheel` for pointers, `:key_down` or
`:key_up` for keys. Tab is reserved. Missing handlers raise. These are
direct semantic events, not native hit-testing or focus traversal.

In the board project, try the same driver with these steps:

```ruby
require "gpui/testing"

app = GPUI::Testing::Driver.load("app.rb")
begin
  app.drag(0, to: 1).command(:save)
  raise "expected save picker" unless app.pending_requests == [:save_path]
  app.reply(:save_path, nil)
  raise "lost changes" unless app.text?("Unsaved changes")
ensure
  app.close
end
```

Drag indexes refer to draggables and drop targets in the current tree,
not pixel coordinates. Reply to the oldest request first: an integer
button index for `:prompt`, an array of strings for `:choose_paths`, a
string for `:save_path` or `:paste`, or nil to cancel. A supplied path
can trigger **real application I/O** in the callback. Use temporary
directories for round-trip tests.
