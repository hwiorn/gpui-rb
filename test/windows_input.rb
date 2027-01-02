# frozen_string_literal: true

require "fiddle/import"

# Sends real input on Windows through the commands of xdotool that the web view test uses.
module WindowsInput
  module User
    extend Fiddle::Importer
    dlload "user32.dll"
    extern "int SetCursorPos(int, int)"
    extern "void mouse_event(unsigned int, unsigned int, unsigned int, int, void*)"
    extern "void keybd_event(unsigned char, unsigned char, unsigned int, void*)"
    extern "short VkKeyScanW(unsigned short)"
    extern "void* FindWindowW(void*, void*)"
    extern "int ClientToScreen(void*, void*)"
    extern "int SetForegroundWindow(void*)"
    extern "void* GetForegroundWindow()"
    extern "unsigned int MapVirtualKeyW(unsigned int, unsigned int)"
  end

  BUTTONS = { 1 => [0x0002, 0x0004], 3 => [0x0008, 0x0010] }.freeze
  KEYS = { "Return" => 0x0d, "BackSpace" => 0x08, "Tab" => 0x09, "Left" => 0x25, "Down" => 0x28, "End" => 0x23,
           "F5" => 0x74, "ctrl" => 0x11, "shift" => 0x10 }.freeze
  EXTENDED = [0x23, 0x25, 0x28].freeze

  module_function

  # Whether the window gets the keys. Windows can refuse to bring one forward.
  def front?(title)
    window = User.FindWindowW(nil, "#{title}\0".encode("UTF-16LE"))
    !window.null? && User.GetForegroundWindow == window
  end

  # The place of the page content on the screen.
  def origin(title)
    window = User.FindWindowW(nil, "#{title}\0".encode("UTF-16LE"))
    raise "no window named #{title}" if window.null?

    User.SetForegroundWindow(window)
    point = Fiddle::Pointer.malloc(8, Fiddle::RUBY_FREE)
    point[0, 8] = [0, 0].pack("l2")
    User.ClientToScreen(window, point)
    point[0, 8].unpack("l2")
  end

  # End the browser of this program's web views, as a crash would.
  def end_browsers
    find = "(Get-CimInstance Win32_Process -Filter \"ParentProcessId=#{$$} and Name='msedgewebview2.exe'\").ProcessId"
    IO.popen(["powershell", "-NoProfile", "-Command", find], &:read).split.each { |id| Process.kill("KILL", id.to_i) }
  end

  def call(command, *words)
    delay = words.index("--delay") ? words.slice!(words.index("--delay"), 2).last / 1000.0 : 0.02
    times = words.index("--repeat") ? words.slice!(words.index("--repeat"), 2).last : 1
    case command
    when "mousemove" then User.SetCursorPos(*words)
    when "mousedown" then User.mouse_event(BUTTONS.fetch(words.first).first, 0, 0, 0, nil)
    when "mouseup" then User.mouse_event(BUTTONS.fetch(words.first).last, 0, 0, 0, nil)
    when "click" then times.times { click(words.first); sleep delay }
    when "type" then words.first.each_char { |letter| press([letter]); sleep delay }
    when "key" then words.each { |keys| press(keys.split("+")); sleep delay }
    else raise ArgumentError, command
    end
  end

  def click(button)
    return User.mouse_event(0x0800, 0, 0, -120, nil) if button == 5

    BUTTONS.fetch(button).each { |event| User.mouse_event(event, 0, 0, 0, nil) }
  end

  def press(keys)
    codes = keys.flat_map do |key|
      next [KEYS[key]] if KEYS[key]

      place = User.VkKeyScanW(key.ord)
      (place >> 8).anybits?(1) ? [KEYS["shift"], place & 0xff] : [place & 0xff]
    end
    codes.each { |code| send_key(code, 0) }
    codes.reverse_each { |code| send_key(code, 2) }
  end

  def send_key(code, event)
    User.keybd_event(code, User.MapVirtualKeyW(code, 0), event | (EXTENDED.include?(code) ? 1 : 0), nil)
  end
end
