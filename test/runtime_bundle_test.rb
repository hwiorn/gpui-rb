# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "open3"
require "shellwords"
require "tmpdir"

class RuntimeBundleTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir("runtime-", __dir__)
    @runtime = File.join(@root, "portable")
    %w[bin gems/lib/gpui lib].each { |dir| FileUtils.mkdir_p(File.join(@runtime, dir)) }
    File.write(path("main.rb"), <<~RUBY)
      require "gpui"
      abort if ENV["GEM_HOME"] || ENV["BUNDLE_GEMFILE"] || defined?(Gem)
      abort unless $LOAD_PATH.all? { |dir| dir.start_with?(File.expand_path("../runtime/", __dir__) + "/") }
      puts [ENV.fetch("USING_FIXTURE"), GPUI::SOURCE, ARGV.first, File.read("asset")].join(":")
    RUBY
    File.write(path("asset"), "value")
    File.write(path("portable/bin/ruby"), <<~SH)
      #!/bin/sh
      export USING_FIXTURE=yes
      exec #{Shellwords.escape(RbConfig.ruby)} "$@"
    SH
    File.chmod(0o755, path("portable/bin/ruby"))
    File.write(path("portable/gems/lib/gpui.rb"), 'module GPUI; SOURCE = "local"; end')
    File.write(path("portable/gems/lib/gpui/gpui_native.bundle"), "fixture")
    File.write(path("portable/lib/credentials.txt"), "not bundled")
    File.write(path("portable/.env"), "not bundled")
    @files = %w[bin/ruby gems/lib/gpui.rb gems/lib/gpui/gpui_native.bundle]
    manifest(@files)
  end

  def path(name)
    File.join(@root, name)
  end

  def manifest(files)
    File.write(path("portable/runtime.json"), JSON.generate(files: files))
  end

  def teardown
    FileUtils.remove_entry_secure(@root)
  end

  def package(success: false, runtime: "portable")
    out, err, status = Open3.capture3(RbConfig.ruby, "-I#{File.expand_path('../lib', __dir__)}",
      File.expand_path("../bin/gpui", __dir__), "package", "out", "main.rb", "asset", "--runtime", runtime, chdir: @root)
    assert_equal success, status.success?, out + err
    refute File.exist?(path("out")) unless success
  end

  def test_relocation_and_isolation
    package(success: true)
    File.rename(path("out"), path("relocated app"))
    FileUtils.remove_entry_secure(@runtime)
    refute File.exist?(path("relocated app/runtime/lib/credentials.txt"))
    refute File.exist?(path("relocated app/runtime/.env"))
    manifest = JSON.parse(File.read(path("relocated app/manifest.json")))
    assert_equal @files, manifest.dig("runtime", "files")
    env = { "GEM_HOME" => @root, "BUNDLE_GEMFILE" => "poison", "RUBYLIB" => @root,
            "RUBYOPT" => "-rnot_existing", "PATH" => "/nonexistent" }
    out, err, status = Open3.capture3(env, path("relocated app/run"), "ok", chdir: @root)
    assert status.success?, err
    assert_equal "yes:local:ok:value\n", out
  end

  # allium:GPUI/LocalNative
  def test_portable_runtime_does_not_need_checkout_build_tools
    loader = "gems/lib/gpui/checkout.rb"
    FileUtils.cp(File.expand_path("../lib/gpui/checkout.rb", __dir__), path("portable/#{loader}"))
    manifest(@files + [loader])
    File.write(path("main.rb"), <<~RUBY)
      require "gpui/checkout"
      abort "build dependencies leaked" if defined?(RbConfig) || defined?(Gem)
      puts "portable"
    RUBY
    package(success: true)
    out, err, status = Open3.capture3(path("out/run"), chdir: @root)
    assert status.success?, err
    assert_equal "portable\n", out
  end

  def test_rejects_invalid_sources
    File.symlink("../asset", path("portable/lib/link"))
    File.symlink("portable", path("redirect"))
    package(runtime: "redirect")
    package(runtime: "..")
    package(runtime: @runtime)
    [@files.drop(1), @files.take(2), @files + ["../asset"], @files + ["lib/link"],
     @files + [".env"], @files + ["bin/ruby"], @files + ["lib/missing.rb"]].each do |bad|
      manifest(bad)
      package
    end
    manifest(@files)
    File.chmod(0o644, path("portable/bin/ruby"))
    package
  end
end
