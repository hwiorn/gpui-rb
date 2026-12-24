# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "tmpdir"
require "open3"

class AppPackageTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir("package-", __dir__)
    @app = File.join(@root, "app")
    Dir.mkdir(@app)
    Dir.mkdir(path("assets"))
    File.write(path("app.rb"), 'puts [File.binread("assets/logo.bin").bytes.join(","), ARGV.first].join(":")')
    File.binwrite(path("assets/logo.bin"), "\0\xff")
    File.write(path("widget.rb"), "module Widget; end")
    File.write(path(".env"), "secret")
    File.write(File.join(@root, "outside.rb"), "abort")
  end

  def teardown
    FileUtils.remove_entry_secure(@root)
  end

  def path(name)
    File.join(@app, name)
  end

  def invoke(*args, success: true)
    command = [RbConfig.ruby, "-I#{File.expand_path('../lib', __dir__)}", File.expand_path("../bin/gpui", __dir__)]
    out, err, status = Open3.capture3(*command, "package", *args, chdir: @app)
    assert_equal success, status.success?, "#{out}\n#{err}"
    refute_empty err unless success
  end

  def test_reproducible_allowlist_and_portable_launcher
    invoke("first", "app.rb", "widget.rb", "assets/logo.bin")
    invoke("second", "app.rb", "assets/logo.bin", "widget.rb")
    files = Dir.glob("**/*", File::FNM_DOTMATCH, base: path("first")).select { |p| File.file?(path("first/#{p}")) }
    assert_equal %w[manifest.json run.rb src/app.rb src/assets/logo.bin src/widget.rb], files.sort
    files.each { |p| assert_equal File.binread(path("first/#{p}")), File.binread(path("second/#{p}")) }
    manifest = JSON.parse(File.read(path("first/manifest.json")))
    assert_equal "app.rb", manifest.fetch("entry")
    assert_equal ">= 3.2", manifest.dig("runtime", "ruby")
    assert_equal ">= 0.0.1.pre.1", manifest.dig("runtime", "gpui")
    out, err, status = Open3.capture3(RbConfig.ruby, path("first/run.rb"), "test", chdir: @root)
    assert status.success?, err
    assert_equal "0,255:test\n", out
  end

  def test_rejects_paths_and_unlisted_traversal
    File.symlink("../outside.rb", path("external.rb"))
    File.symlink("assets", path("linked"))
    [[], ["dest"], ["dest", "widget.rb", ".env"], ["dest", "assets/logo.bin"],
     ["dest", "../outside.rb"], ["dest", path("app.rb")], ["dest", "external.rb"],
     ["dest", "app.rb", "linked/logo.bin"], ["dest", "app.rb", "../outside.rb"],
     ["dest", "app.rb", "assets"], ["dest", "app.rb", "missing"],
     ["dest", "app.rb", "app.rb"], ["../dest", "app.rb"]].each do |args|
      invoke(*args, success: false)
      refute File.exist?(path("dest"))
    end
  end

  def test_no_overwrite_or_target_link
    Dir.mkdir(path("dest"))
    File.write(path("dest/run.rb"), "old")
    invoke("dest", "app.rb", success: false)
    assert_equal "old", File.read(path("dest/run.rb"))
    File.symlink("..", path("shortcut"))
    invoke("shortcut", "app.rb", success: false)
    refute File.exist?(File.join(@root, "run.rb"))
  end
end
