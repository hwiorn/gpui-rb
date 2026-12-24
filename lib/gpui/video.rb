# frozen_string_literal: true

module GPUI
  Video = Data.define(:path, :playing, :loop, :style)

  class Builder
    def video(path, playing: true, loop: false, style: nil)
      raise TypeError, "expected String video path" unless path.is_a?(String)
      unless [playing, loop].all? { |flag| flag.equal?(true) || flag.equal?(false) }
        raise TypeError, "playing and loop must be booleans"
      end
      if path.match?(%r{\A(?:[a-z][\w+.-]*:|//|\\\\)}i) || !path.match?(/\.(mp4|mov)\z/i) || !File.file?(path)
        raise ArgumentError, "expected trusted local MP4 or MOV"
      end
      path = File.realpath(path)
      raise ArgumentError, "invalid ISO video signature" unless File.binread(path, 8)&.byteslice(4, 4) == "ftyp"

      append(Video.new(path.freeze, playing, loop, Style.new(width: 320, height: 180).merge(style)))
    end
  end

  class VideoPlayer
    FRAME_BYTES = 54 + 320 * 180 * 3
    attr_reader :path, :bmp

    def initialize(path)
      @path = path
      @buffer = String.new(encoding: Encoding::BINARY)
      @next_frame = 0
    end

    def configure(video)
      @finished = false if !@playing && video.playing
      @playing = video.playing
      @repeat = video.loop
    end

    def busy?
      @playing && !@finished
    end

    def poll
      return unless busy?
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      return if now < @next_frame

      start unless @pid
      while @buffer.bytesize < FRAME_BYTES
        part = @read.read_nonblock(FRAME_BYTES - @buffer.bytesize, exception: false)
        return if part == :wait_readable
        return finish unless part
        @buffer << part
      end
      @bmp = @buffer.unpack1("H*")
      @buffer.clear
      @delivered = true
      @next_frame = now + 0.1
      true
    end

    def close
      @read&.close
      return unless @pid

      unless Process.wait(@pid, Process::WNOHANG)
        begin
          Process.kill("KILL", @pid)
        rescue Errno::ESRCH
          # FFmpeg exited between wait and signal. Reap it below.
        end
        Process.wait(@pid)
      end
      @pid = nil
    end

    private

    def start
      @delivered = false
      # Only the inherited descriptor may be read. Never pass a user path to FFmpeg.
      File.open(path, "rb") do |source|
        @read, output = IO.pipe(binmode: true)
        begin
          @pid = Process.spawn("ffmpeg", "-nostdin", "-loglevel", "error", "-threads", "1",
                               "-protocol_whitelist", "fd", "-f", "mov", "-fd", "0", "-i", "fd:",
                               "-map", "0:v:0", "-an", "-sn", "-dn", "-vf",
                               "fps=10,scale=320:180:force_original_aspect_ratio=decrease,pad=320:180:(ow-iw)/2:(oh-ih)/2",
                               "-c:v", "bmp", "-pix_fmt", "bgr24", "-f", "image2pipe", "pipe:1",
                               in: source, out: output)
        rescue Errno::ENOENT
          raise LoadError, "video playback requires FFmpeg with fd protocol support"
        ensure
          output.close
          @read.close unless @pid
        end
      end
    end

    def finish
      _, status = Process.wait2(@pid)
      @pid = nil
      @read.close
      raise IOError, "FFmpeg failed to decode #{path} (#{status})" unless status.success? && @delivered && @buffer.empty?
      @finished = !@repeat
      false
    end
  end

  class Session
    private def encode_video(node)
      index = @video_count
      @video_count += 1
      player = @videos[index]
      if player&.path != node.path
        player&.close
        player = @videos[index] = VideoPlayer.new(node.path)
      end
      player.configure(node)
      { kind: :video, bmp: player.bmp, style: node.style.pixels }
    end
  end
end
