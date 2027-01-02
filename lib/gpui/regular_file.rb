# frozen_string_literal: true

module GPUI
  # Opens a path for reading only when it names a regular file itself, never through a link.
  module RegularFile
    WINDOWS = RUBY_PLATFORM.match?(/mingw|mswin/)

    # Ruby before 4.1 reports no device for an open file on Windows. File numbers are unique
    # within one volume, and a path does not change its volume without a link.
    def self.identity(stat) = WINDOWS ? [stat.ino] : [stat.dev, stat.ino]

    def self.open(path, refusal)
      before = File.lstat(path)
      raise refusal unless before.file?

      # Windows cannot refuse links while opening, so compare what was opened with the path.
      mode = WINDOWS ? File::RDONLY : File::RDONLY | File::NOFOLLOW | File::NONBLOCK
      File.open(path, mode) do |file|
        stat = file.stat
        raise refusal unless stat.file? && (!WINDOWS || identity(stat) == identity(before))

        yield file
      end
    end
  end
  private_constant :RegularFile
end
