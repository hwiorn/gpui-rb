# frozen_string_literal: true

require "gpui/testing"
require "tmpdir"

# Runs either the original examples or the app.rb files scaffolded from an installed gem.
abort "usage: ruby test/templates.rb [SCAFFOLD_ROOT]" if ARGV.length > 1

def check(name)
  app = ARGV.empty? ? File.expand_path("../examples/#{name}.rb", __dir__) : File.join(ARGV.first, name, "app.rb")
  driver = GPUI::Testing::Driver.load(app)
  begin
    yield driver
    abort "#{name}: native platform loaded" if $LOADED_FEATURES.any? { |path| path.match?(%r{/gpui_native\.(bundle|so|dll)\z}) }
  ensure
    driver.close
  end
  abort "#{name}: driver still open" unless driver.closed?
  puts "Template interaction verified: #{name}"
end

def expect(driver, text)
  abort "Missing #{text.inspect}: #{driver.texts.inspect}" unless driver.text?(text)
end

# allium:GPUI/TemplateInteraction
check("hello") { |app| expect(app, "Hello, Ruby!") }
check("counter") do |app|
  frame = JSON.parse(app.snapshot)
  width, height = frame.fetch("window").fetch("size")
  abort "counter needs a compact viewport" unless width && height && width <= 360 && height <= 220
  expect(app.press("+").press("+").press("-"), "Count: 1")
end
check("calculator") do |app|
  %w[1 2 + 4 =].each { |key| app.press(key) }
  expect(app, "16")
end
check("retro") do |app|
  %w[5 × 8 =].each { |key| app.press(key) }
  expect(app, "5 × 8 = 40")
end
check("planner") do |app|
  app.press("New task").fill("What needs doing?", "Send notes").press("Save")
  expect(app, "2 of 5 tasks done")
  app.press("Mark done", occurrence: 0).press("Done")
  expect(app, "Send notes")
  app.press("Send notes").press("Delete").press("All")
  expect(app, "2 of 4 tasks done")
  abort "deleted task is visible" if app.text?("Send notes")
end
check("inventory") do |app|
  app.press("Stock").fill("Find SKU, product or bin", "INV-100000").activate_row(0)
  expect(app.fill("0 to 99999", "17").press("Save stock"), "In stock: 17")
  expect(app.press("Reset"), "INV-100000")
  app.press("New product").fill("Product name", "Steel tray").press("Add product")
  expect(app, "INV-100001")
  expect(app.press("Delete").press("Confirm delete"), "100000 of 100000 records")
end
check("market") do |app|
  app.select_row(99_999).press("Step").press("5m").press("Line").press("Buy")
  expect(app, "Simulated fill · SIM99999")
  expect(app, "Position 10")
  expect(app.press("Sell"), "Position 0")
  expect(app.press("Sell"), "Insufficient position")
  expect(app.pointer(:wheel, x: 100, y: 40, delta_y: 1), "Live · 30 bars")
  expect(app.key(:key_down, "left"), "History · 30 bars")
  expect(app.press("Live"), "Live · 30 bars")
end
check("studio") do |app|
  app.press("notes.md").fill("Document text", "서울 · 星 🌙")
  app.fill("Find", "星").fill("Replace with", "밤").press("Next").press("Replace")
  expect(app, "서울 · 밤 🌙")
  expect(app.press("main.rb").press("notes.md").press("Undo"), "서울 · 星 🌙")
  expect(app.press("Redo").press("Save"), "Saved in memory")
  expect(app, "No unsaved changes")
  expect(app.fill("Line:Column", "1:2").press("Go"), "Line 1, column 2")
  expect(app.fill("Find", "서울").press("Previous"), "Match at character 1")
end

# allium:GPUI/CalendarApp allium:GPUI/DeskDelivery
check("booking") do |app|
  expect(app.press("29").press("14:00").press("Confirm booking"), "Confirmed: 2028-02-29 at 14:00")
end

# allium:GPUI/WorkbenchTemplates
check("intake") do |app|
  expect(app.press("Create badge"), "Enter a name")
  app.fill("Full name", "정민").fill("Email", "visitor@example.org").submit("Email")
  expect(app, "Badge ready")
  expect(app, "정민")
  expect(app.press("Another badge"), "Create badge")
end
check("board") do |app|
  expect(app.drag(0, to: 1), "Doing · 3")
  expect(app.command(:undo), "Ready · 2")
  app.command(:new_card).fill("Card title", "Review proofs").press("Add card")
  Dir.mktmpdir do |dir|
    path = File.join(dir, "board.json")
    app.command(:save)
    abort "missing simulated save request" unless app.pending_requests == [:save_path]
    expect(app.reply(:save_path, path), "Saved locally")
    app.command(:undo).command(:open).reply(:prompt, 1).reply(:choose_paths, [path])
    expect(app, "Review proofs")
    expect(app, "No unsaved changes")
    abort "unexpected pending request" unless app.pending_requests.empty?
  end
end
