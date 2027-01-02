# frozen_string_literal: true

require "fileutils"
require "digest"
require "json"
require "tmpdir"

abort "usage: bundle exec ruby script/check.rb" unless ARGV.empty?
Dir.chdir(File.expand_path("..", __dir__))
ENV.delete("GPUI_GUI_TESTS")

def run(*args)
  puts "+ #{args.join(' ')}"
  system(*args, exception: true)
end

run_tests = proc do |*args|
  if defined?(Bundler)
    gem_path = Gem.path.join(File::PATH_SEPARATOR)
    bin_paths = Gem.path.map { |dir| File.join(dir, "bin") }.select { |dir| File.directory?(dir) }
    test_path = (bin_paths + [ENV.fetch("PATH")]).uniq.join(File::PATH_SEPARATOR)
    Bundler.with_unbundled_env { run({ "GEM_PATH" => gem_path, "PATH" => test_path }, *args) }
  else
    run(*args)
  end
end

run_tests.call(RbConfig.ruby, "-Ilib", "-e", 'Dir["test/*_test.rb"].sort.each { |path| require_relative path }')
run_tests.call(RbConfig.ruby, "-Ilib", "test/templates.rb")
run("steep", "check", "-j1")
run(RbConfig.ruby, "-Ilib", "test/api_surface.rb")
run(RbConfig.ruby, "script/api_map.rb")
run(RbConfig.ruby, "test/diagnostics.rb")
run(RbConfig.ruby, "test/completion.rb")
manifest = %w[--manifest-path ext/gpui/Cargo.toml]
run("cargo", "fmt", *manifest, "--check")
run("cargo", "test", *manifest, "--locked", "--test", "headless", "--test", "editor", "--test", "highlights", "--test", "web_view")

# Read the actual cdylib path from Cargo, including custom CARGO_TARGET_DIRs.
def build(manifest, crate, destination)
  cmd = ["cargo", "rustc", *manifest, "--lib", "--locked", "--message-format=json-render-diagnostics"]
  # A shared target cache can otherwise return another checkout's driver.
  sources = Dir["ext/gpui/src/**/*.rs", "test/platform/driver.rs"].sort
  stamp = Digest::SHA256.hexdigest(sources.map { |name| File.binread(name) }.join("\0"))
  cmd.concat(["--", "-C", "metadata=gpui_#{stamp}"])
  cmd.concat(%w[-C link-arg=-Wl,-undefined,dynamic_lookup]) if RUBY_PLATFORM.include?("darwin")
  binaries = []
  IO.popen(cmd) do |io|
    io.each_line do |line|
      next unless line.start_with?("{")

      message = JSON.parse(line)
      next unless message["reason"] == "compiler-artifact" && message.dig("target", "name") == crate

      binaries.concat(message.fetch("filenames").grep(/\.(so|dylib|dll)\z/))
    end
  end
  abort "expected one freshly built extension for #{crate}" unless $?.success? && binaries.one?
  FileUtils.mkdir_p(File.dirname(destination))
  FileUtils.cp(binaries.first, destination)
end

Dir.mktmpdir do |dir|
  extension = RbConfig::CONFIG.fetch("DLEXT")
  path = File.join(dir, "gpui", "gpui_native.#{extension}")
  build(manifest, "gpui_native", path)
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "-r#{path}", "test/native_schema.rb")
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "-r#{path}", "test/native_demos.rb")
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "-r#{path}", "test/ports_verify.rb", "--native")
end

Dir.mktmpdir do |dir|
  manifest = %w[--manifest-path test/platform/Cargo.toml]
  run("cargo", "fmt", *manifest, "--check")
  build(manifest, "gpui_event_driver", File.join(dir, "gpui_test_platform.#{RbConfig::CONFIG.fetch('DLEXT')}"))
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "test/platform/events.rb")
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "test/platform/keys.rb")
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "test/platform/lists.rb")
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "test/platform/ports.rb")
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "test/platform/port_events.rb")
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "test/platform/dynamic_windows.rb")
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "test/platform/table_keys.rb")
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "test/platform/flow.rb")
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "test/platform/studio.rb")
  run(RbConfig.ruby, "-Ilib", "-I#{dir}", "test/platform/workbench.rb")
  # Keep the production extension and TestPlatform in separate processes.
  demos = Dir["test/platform/{native,surface}_*.rb"].sort
  abort "missing native example tests" unless demos.include?("test/platform/native_examples.rb")
  demos.each { |path| run(RbConfig.ruby, "-Ilib", "-I#{dir}", path) }
end
