# Temporary: loaded into the input test, says which window has the keyboard at each key.
require_relative "../../test/windows_input"
module Keyboard
  extend Fiddle::Importer
  dlload "user32.dll"
  extern "void* GetForegroundWindow()"
  extern "int GetGUIThreadInfo(unsigned int, void*)"
  extern "int GetClassNameW(void*, void*, int)"
  extern "int GetWindowTextW(void*, void*, int)"
  def self.text(window, call)
    return "none" if window.to_i.zero?
    buffer = "\0" * 512
    length = public_send(call, window, buffer, 255)
    buffer.byteslice(0, length * 2).force_encoding("UTF-16LE").encode("UTF-8")
  end
  def self.now
    info = [72].pack("L") + "\0" * 68
    GetGUIThreadInfo(0, info)
    focus = info.byteslice(16, 8).unpack1("Q")
    front = GetForegroundWindow()
    "front=#{text(front, :GetWindowTextW)}/#{text(front, :GetClassNameW)} focus=#{text(focus, :GetClassNameW)}"
  end
  def call(command, *words)
    before = Keyboard.now if %w[type key click].include?(command)
    super
  ensure
    warn "KEYBOARD #{command} #{words.join(" ")} | #{before} | after #{Keyboard.now}" if before
  end
end
WindowsInput.singleton_class.prepend(Keyboard)
