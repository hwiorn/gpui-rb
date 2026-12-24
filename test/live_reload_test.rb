# frozen_string_literal: true

require "minitest/autorun"
require "open3"
require "tmpdir"
require "stringio"
require "timeout"
require "gpui"

class LiveReloadTest < Minitest::Test
  def test_opt_in_only
    [true, false].each do |preserve|
      Dir.mktmpdir("reload", __dir__) do |dir|
        file = File.join(dir, "app.rb")
        File.write(file, <<~APP)
          require "gpui"
          GPUI.state(1, key: :count).value = 42
          GPUI.state("before", key: "other").value = "private"
          GPUI.state(1).value = 99
          STDOUT.sync = true
          puts "ready"
          sleep 10
        APP
        cmd = [RbConfig.ruby, "-I#{File.expand_path('../lib', __dir__)}", File.expand_path("../bin/gpui", __dir__), "dev"]
        cmd << "--preserve" if preserve
        Open3.popen2e(*cmd, chdir: dir) do |_, stream, process|
          Timeout.timeout(10) do
            lines = stream.each_line.take_while { |line| line != "ready\n" }
            refute process.join(0.1), lines.join
            File.write(file, <<~APP)
              require "gpui"
              puts [GPUI.state(0, key: :count).value, GPUI.state(false, key: "other").value, GPUI.state(0).value].join(",")
            APP
            assert_includes stream.read, preserve ? "42,false,0" : "0,false,0"
            assert process.value.success?
            assert_equal ["app.rb"], Dir.children(dir)
          end
        ensure
          Process.kill("TERM", process.pid) if process.alive?
        end
      end
    end
  end

  def test_rejected_state
    require "gpui/reload"
    ["bad", '{"data":[]}', "a" * 4097].each do |input|
      assert_raises(ArgumentError) { GPUI::Reload.read(StringIO.new(input + "\n")) }
    end
    channel = GPUI::Reload.new({}, StringIO.new)
    assert_raises(ArgumentError) { channel.state("secret" * 10_000, :oversize) }
    assert_raises(ArgumentError) { channel.state(Object.new, :unsafe) }
    assert_raises(ArgumentError) { channel.state(1, "") }
    channel.state(1, :count)
    assert_raises(ArgumentError) { channel.state(2, "count") }
  end
end
