# frozen_string_literal: true

require "gpui"

# @type var todos: Array[String]
todos = []
samples = %w[Milk Apple Cat Book Rain]
add = lambda do |text|
  message = text.delete_prefix("create").strip
  todos << (message.empty? ? samples.fetch(todos.size % samples.size) : message)
end

# Keep the model in the terminal. Only an explicit "open" needs a display.
if $PROGRAM_NAME == __FILE__ && ARGV == ["--terminal"]
  # @type var display: IO?
  display = nil
  puts "Commands: create [message], ls, open, close, quit"
  begin
    $stdin.each_line do |line|
      text = line.strip
      pid = display&.pid
      if pid && Process.waitpid(pid, Process::WNOHANG)
        display&.close
        display = nil
      end
      case text
      when "open"
        next if display

        library = File.expand_path("../../lib", File.dirname(__FILE__))
        child = IO.popen([RbConfig.ruby, "-I", library, __FILE__, "--display"], "w")
        raise IOError, "unable to open a display process" unless child

        display = child
        child.sync = true
        child.puts(todos)
      when "close"
        display&.close
        display = nil
      when "quit" then break
      when "ls"
        puts "No tasks yet" if todos.empty?
        todos.each_with_index { |task, index| puts "#{index + 1}. #{task}" }
      when /\Acreate(?: |\z)/
        add.call(text)
        puts "Added task #{todos.size}"
        display&.puts(todos.last)
      when "" then next
      else puts "Unknown command"
      end
    rescue Errno::EPIPE
      display&.close
      display = nil
      warn "The display closed. Type open to reconnect."
    end
  ensure
    display&.close
  end
  exit
end

if $PROGRAM_NAME == __FILE__ && ARGV == ["--display"]
  items = GPUI.state(todos)
  # @type var receive: ^() -> void
  receive = lambda do
    GPUI.tasks.async { $stdin.gets }.on_success do |line|
      if line
        items.value = items.value + [line.chomp]
        receive.call
      else
        GPUI.desktop.close
      end
    end
  end
  GPUI.run(title: "Tasks", size: [480, 400], on_open: receive) do |ui|
    ui.text("Terminal tasks", size: 20, weight: :bold)
    ui.text("Use the terminal to add items or close this window.")
    ui.scroll(height: 310, gap: 6) do |list|
      list.text("No tasks yet") if items.value.empty?
      items.value.each_with_index { |task, index| list.text("#{index + 1}. #{task}") }
    end
  end
  exit
end

command = GPUI.state("")
visible = GPUI.state(false)
listing = GPUI.state(false)
status = GPUI.state("Ready")
# @type var execute: GPUI::input_handler
execute = lambda do |line|
  text = line.strip
  command.value = ""
  listing.value = false
  case text
  when "open", "close"
    visible.value = text == "open"
    status.value = visible.value ? "Preview opened" : "Preview closed"
  when "ls"
    listing.value = true
    status.value = "Tasks: #{todos.size}"
  when "quit"
    GPUI.desktop.close
  when /\Acreate(?: |\z)/
    add.call(text)
    status.value = "Added task #{todos.size}"
  else
    status.value = "Unknown command"
  end
end

GPUI.run(title: "Switchable task display", size: [540, 450]) do |ui|
  ui.column(gap: 10, style: GPUI.style(padding: 16)) do |page|
    page.text("Task console", size: 22, weight: :bold)
    page.text("Open and close the preview, not the OS display.")
    page.text("create [message]   /   ls   /   open   /   close   /   quit")
    page.row(gap: 8) do |bar|
      bar.input(command, placeholder: "Command", on_submit: execute, style: GPUI.style(width: 390))
      bar.button("Run") { execute.call(command.value) }
    end
    page.text(status.value)
    if visible.value || listing.value
      page.text(visible.value ? "Task preview" : "Console output", weight: :bold)
      page.scroll(height: 160, gap: 6) do |list|
        list.text("No tasks yet") if todos.empty?
        todos.each_with_index { |todo, index| list.text("#{index + 1}. #{todo}") }
      end
    end
  end
end
