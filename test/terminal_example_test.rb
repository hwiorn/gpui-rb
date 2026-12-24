# frozen_string_literal: true

require "minitest/autorun"
require "open3"
require "tmpdir"
require "json"

class TerminalExampleTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SCRIPT = File.join(ROOT, "examples/gpui/toggle_headless.rb")

  # Preloaded in both processes, so even a regression cannot reach the OS renderer.
  DRIVER = <<~'RUBY'
    require "gpui"
    require "timeout"
    GPUI.define_singleton_method(:native_run) { |*| abort "no native event loop" }
    GPUI.define_singleton_method(:windows) { |*| abort "no OS windows" }
    GPUI.define_singleton_method(:run) do |**args, &block|
      abort "a terminal session must start headless" unless ARGV == ["--display"]
      session = GPUI::Session.new(**args, &block)
      session.snapshot
      session.start
      Timeout.timeout(8) do
        loop do
          session.poll
          break if session.drain_effects.any? { |wire| JSON.parse(wire).fetch("kind") == "close" }
          Thread.pass
        end
      end
      puts "display: #{session.snapshot}"
    ensure
      session&.close
    end
  RUBY

  def terminal(input)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "headless.rb"), DRIVER)
      env = { "RUBYLIB" => [dir, File.join(ROOT, "lib")].join(File::PATH_SEPARATOR),
              "RUBYOPT" => "-rheadless" }
      out, err, status = Open3.capture3(env, RbConfig.ruby, SCRIPT, "--terminal", stdin_data: input, chdir: dir)
      assert status.success?, err
      assert_empty err
      out
    end
  end

  def test_terminal_reopens_without_losing_tasks_and_ends_the_display_at_eof
    out = terminal("create Pear\nopen\nopen\ncreate Two apples\nclose\ncreate Plum\nls\nopen\n")
    frames = out.lines.grep(/^display: /)
    assert_equal 2, frames.size
    assert_includes frames.first, "1. Pear"
    assert_includes frames.first, "2. Two apples"
    refute_includes frames.first, "3. Plum"
    assert_includes frames.last, "1. Pear"
    assert_includes frames.last, "3. Plum"
    assert_includes out.lines, "3. Plum\n"
  end

  def test_no_display_is_created_for_headless_commands
    out = terminal("create\nls\nopen DISPLAY=:1\nquit\nopen\n")
    assert_includes out, "1. Milk"
    assert_includes out, "Unknown command"
    refute_includes out, "display:"
  end

  def test_inspect_does_not_enter_the_terminal
    out, err, status = Open3.capture3(RbConfig.ruby, "#{ROOT}/bin/gpui", "example", "--inspect",
                                    "toggle_headless", "--terminal", stdin_data: "ls\nquit\n")
    assert status.success?, err
    assert_equal "root", JSON.parse(out).fetch("kind")
  end
end
