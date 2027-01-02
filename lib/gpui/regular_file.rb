# frozen_string_literal: true

module GPUI
  # Opens a path for reading only when it names a regular file itself, never through a link.
  module RegularFile
    WINDOWS = RUBY_PLATFORM.match?(/mingw|mswin/)

    def self.open(path, refusal)
      before = File.lstat(path)
      raise refusal unless before.file?

      # Windows cannot refuse links while opening, so compare what was opened with the path.
      mode = WINDOWS ? File::RDONLY : File::RDONLY | File::NOFOLLOW | File::NONBLOCK
      File.open(path, mode) do |file|
        stat = file.stat
        same = !WINDOWS || [stat.dev, stat.ino] == [before.dev, before.ino]
        raise refusal unless stat.file? && same

        yield file
      end
    end
  end
  private_constant :RegularFile
end
