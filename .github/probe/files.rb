# Temporary: which file guarantees does Ruby give on Windows?
require "tmpdir"; require "tempfile"
def try(name) = puts("#{name}: #{begin; yield.inspect; rescue SystemCallError, StandardError, NotImplementedError => e; "#{e.class} #{e.message[0, 90]}"; end}")
puts RUBY_DESCRIPTION
try("constants") { %i[NOFOLLOW NONBLOCK SHARE_DELETE BINARY].to_h { |c| [c, File.const_defined?(c) && File.const_get(c)] } }
Dir.mktmpdir do |dir|
  a = File.join(dir, "a"); File.binwrite(a, "old"); share = File::RDONLY | File::SHARE_DELETE
  try("identity") { File.open(a) { |f| [f.stat.dev, f.stat.ino, File.lstat(a).dev, File.lstat(a).ino, File.stat(a).ino] } }
  try("identity other") { b = File.join(dir, "b"); File.binwrite(b, "x"); File.lstat(b).ino }
  try("flock twice") { File.open(a, share) { |f| [f.flock(File::LOCK_EX | File::LOCK_NB), File.open(a, share) { |g| g.flock(File::LOCK_EX | File::LOCK_NB) }] } }
  try("shared flock twice") { File.open(a, share) { |f| [f.flock(File::LOCK_SH | File::LOCK_NB), File.open(a, share) { |g| g.flock(File::LOCK_SH | File::LOCK_NB) }] } }
  try("read while locked") { File.open(a, share) { |f| f.flock(File::LOCK_EX | File::LOCK_NB); [f.read, (File.binread(a) rescue $!.class)] } }
  [["plain", File::RDONLY], ["share", share]].each do |kind, mode|
    [false, true].each do |lock|
      [false, true].each do |closed|
        try("replace target=#{kind} lock=#{lock} temp_closed=#{closed}") do
          File.binwrite(a, "old")
          Tempfile.create("t", dir) do |t|
            t.write("new"); t.flush; t.fsync; before = t.stat.ino; t.close if closed
            File.open(a, mode) { |f| f.flock(File::LOCK_EX) if lock; File.rename(t.path, a) }
            [File.binread(a), File.lstat(a).ino == before]
          end
        end
      end
    end
  end
  try("replace closed target") { Tempfile.create("t", dir) { |t| t.write("n2"); i = t.stat.ino; t.close; File.rename(t.path, a); [File.binread(a), File.lstat(a).ino == i] } }
  [false, true].each { |closed| try("link temp_closed=#{closed}") { Tempfile.create("t", dir) { |t| t.write("l"); t.flush; i = t.stat.ino; t.close if closed; n = File.join(dir, "l#{closed}"); File.link(t.path, n); [File.lstat(n).ino == i, File.binread(n)] } } }
  try("link exists") { Tempfile.create("t", dir) { |t| File.link(t.path, a) } }
  try("symlink") { s = File.join(dir, "s"); File.symlink(a, s); [File.lstat(s).file?, File.open(s) { |f| f.stat.ino == File.lstat(s).ino }, File.open(s) { |f| f.stat.ino == File.lstat(a).ino }] }
  try("device lstat") { [File.lstat("NUL").file?, File.lstat(File.join(dir, "NUL")).file?] }
  try("directory open") { File.open(dir) { 1 } }
  try("pipe lstat") { File.lstat('\\\\.\\pipe\\nothing').file? }
  try("mode excl") { File.open(File.join(dir, "x"), File::WRONLY | File::CREAT | File::EXCL, 0o600) { |f| f.write("x") } }
end
