# frozen_string_literal: true

require "minitest/autorun"
require "gpui"
require "tmpdir"
require "timeout"

class VideoTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "local ; test.mp4")
    File.binwrite(@path, "\0\0\0\x18ftypisom")
  end

  def teardown
    @session&.close
    FileUtils.remove_entry_secure(@dir)
  end

  def test_snapshot_is_inert
    @session = GPUI::Session.new { |ui| ui.video(@path) }
    video = JSON.parse(@session.snapshot).fetch("children").first
    assert_equal "video", video["kind"]
    assert_nil video["bmp"]
    refute @session.busy?
    assert_nil @session.poll
  end

  def test_trusted_local_files_only
    ["https://example.org/movie.mp4", "//server/share.mp4", "pipe:0", "missing.mp4"].each do |path|
      assert_raises(ArgumentError) { GPUI.build { |ui| ui.video(path) } }
    end
    File.write(@path, "#EXTM3U\nhttps://example.org/movie.mp4")
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.video(@path) } }
  end

  def test_on_open_can_remove_a_video_before_starting_any_decoder
    visible = GPUI.state(true)
    @session = GPUI::Session.new(on_open: -> { visible.value = false }) { |ui| ui.video(@path) if visible.value }
    assert_decoder_not_started
  end

  def test_timer_can_pause_a_video_before_starting_any_decoder
    playing = GPUI.state(true)
    @session = GPUI::Session.new(on_open: -> { GPUI.tasks.after(0) { playing.value = false } }) do |ui|
      ui.video(@path, playing: playing.value)
    end
    assert_decoder_not_started
  end

  def test_closing_does_not_start_a_decoder
    @session = GPUI::Session.new(on_open: -> { GPUI.desktop.close }) { |ui| ui.video(@path) }
    assert_decoder_not_started
  end

  private def assert_decoder_not_started
    path = ENV["PATH"]
    ENV["PATH"] = @dir
    @session.snapshot
    @session.start
    @session.poll
    @session.drain_effects
    refute @session.busy?
  ensure
    ENV["PATH"] = path
  end

  def test_corrupt_file_fails_only_on_playback
    skip "requires ffmpeg" unless system("ffmpeg", "-version", out: File::NULL)
    @session = GPUI::Session.new { |ui| ui.video(@path) }
    @session.snapshot
    @session.start
    error = assert_raises(IOError) do
      Timeout.timeout(5) do
        loop do
          @session.poll
          sleep 0.01
        end
      end
    end
    assert_includes error.message, "FFmpeg failed"
  end

  def test_play_pause_resume_loop_and_close
    skip "requires ffmpeg" unless system("ffmpeg", "-version", out: File::NULL)
    assert system("ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-f", "lavfi",
                  "-i", "testsrc2=size=80x48:rate=10:duration=0.4", "-c:v", "mpeg4", @path)
    playing = GPUI.state(false)
    @session = GPUI::Session.new { |ui| ui.video(@path, playing: playing.value, loop: true) }
    @session.snapshot
    @session.start
    refute @session.busy?
    playing.value = true
    frames = []
    Timeout.timeout(8) do
      while frames.length < 8
        patch = @session.poll
        bmp = JSON.parse(patch).dig("patch", 0, 1, "bmp") if patch
        frames << bmp if patch && bmp
        sleep 0.01
      end
    end
    assert frames.all? { |bmp| bmp.start_with?("424d") && bmp.size == 345_708 }
    assert_operator frames.uniq.size, :>, 1
    playing.value = false
    @session.poll
    refute @session.busy?
    playing.value = true
    @session.poll
    assert @session.busy?
    @session.poll
    pid = @session.instance_variable_get(:@videos).first.instance_variable_get(:@pid)
    assert_kind_of Integer, pid
    @session.close
    assert_raises(Errno::ECHILD) { Process.wait(pid, Process::WNOHANG) }
    refute @session.busy?
    assert_nil @session.poll
  end
end
