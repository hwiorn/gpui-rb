# frozen_string_literal: true

require "gpui"
require_relative "reload"

socket = UNIXSocket.for_fd(3)
socket.close_on_exec = true
GPUI.instance_variable_set(:@reload, GPUI::Reload.new(GPUI::Reload.read(socket), socket))
