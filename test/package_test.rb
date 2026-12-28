require "minitest/autorun"
require_relative "../script/native"

class PackageTest < Minitest::Test
  def test_build_environment_preserves_flags_and_rejects_private_paths
    env = Native.build_environment({ "RUSTFLAGS" => "--cfg custom" }, "/home/runner", "/build/cache")
    assert_includes env.fetch("RUSTFLAGS"), "--cfg custom"
    assert_includes env.fetch("RUSTFLAGS"), "--remap-path-prefix=/home/runner=/build/home"
    assert_includes env.fetch("RUSTFLAGS"), "--remap-path-prefix=/build/cache=/build/cargo"
    assert_raises(RuntimeError) { Native.build_environment({"CARGO_ENCODED_RUSTFLAGS" => "override"}) }
    assert_raises(RuntimeError) { Native.build_environment({}, "/path with spaces") }
    Dir.mktmpdir do |dir|
      binary = File.join(dir, "gpui_native.bundle")
      File.binwrite(binary, "\xFF\0#{Dir.home}/.cargo/registry".b)
      assert_raises(RuntimeError) { Native.check_private_paths(binary) }
      File.binwrite(binary, "\xFF\0/build/cargo/registry".b)
      Native.check_private_paths(binary)
      # Another path can continue the name of a private one.
      File.binwrite(binary, "\0/build/cargo/registry/src#{dir}er.rs\0".b)
      Native.check_private_paths(binary, [dir])
      File.binwrite(binary, "\0#{dir}/src/lib.rs\0".b)
      error = assert_raises(RuntimeError) { Native.check_private_paths(binary, [dir]) }
      assert_includes error.message, "#{dir}/src/lib.rs"
    end
  end

  def test_platform_and_abi
    assert_equal "arm64-darwin", Native.platform("arm64-darwin-27")
    assert_equal "x86_64-linux-gnu", Native.platform("x86_64-linux")
    assert_raises(ArgumentError) { Native.platform("unknown") }
    assert_equal ["3.2", "3.3", "3.4", "4.0", "4.1"], Native.abis("3.2,3.3,3.4,4.0,4.1")
    assert_raises(ArgumentError) { Native.abis("3.2,3.4") }
    assert_raises(ArgumentError) { Native.abis("../bad") }
  end

  def test_incomplete_bundle
    error = assert_raises(RuntimeError) { Native.package("arm64-darwin", "3.2", "missing-artifacts") }
    assert_match(/notice artifact/, error.message)
    assert_raises(ArgumentError) { Native.package("../bad", "4.0", "missing-artifacts") }
  end
end

class ArtifactTest < Minitest::Test
  TARGET = "arm64-darwin"

  def setup
    @tmp = Dir.mktmpdir("package-", Dir.pwd)
  end

  def teardown
    FileUtils.remove_entry_secure(@tmp)
  end

  def artifact(abi, cpu: 0x0100000c, source: Native.digest, payload: abi, report: {})
    dir = File.join(@tmp, TARGET, abi)
    FileUtils.mkdir_p(dir)
    file = File.join(dir, "gpui_native.bundle")
    File.binwrite(file, [0xfeedfacf, cpu, 0, 6].pack("V4") + ("\0" * 48) + payload)
    notices = File.join(dir, "THIRD_PARTY_NOTICES.json")
    File.write(notices, JSON.generate({
      target: "aarch64-apple-darwin", cargo_lock_sha256: Digest::SHA256.file("ext/gpui/Cargo.lock").hexdigest,
      packages: [{name: "demo", version: "1", license: "MIT", files: {"LICENSE" => "demo text"}}], missing: []
    }.merge(report)))
    File.write(File.join(dir, "manifest.json"), JSON.generate(
      platform: TARGET, abi: abi, source: source, sha256: Digest::SHA256.file(file).hexdigest,
      notices: Digest::SHA256.file(notices).hexdigest
    ))
    file
  end

  def test_mixed_sources_duplicate_binaries_and_wrong_architecture
    artifact("3.4")
    artifact("4.0", source: "stale")
    assert_raises(RuntimeError) { package }
    artifact("4.0", cpu: 0x01000007)
    assert_raises(RuntimeError) { package }
    artifact("4.0", payload: "3.4")
    assert_raises(RuntimeError) { package }
    File.open(artifact("4.0"), "ab") { |f| f << "tampered" }
    assert_raises(RuntimeError) { package }
  end

  def test_combined_artifact
    artifact("3.4")
    artifact("4.0")
    gem = Gem::Package.new(package)
    assert_includes gem.contents, "THIRD_PARTY_NOTICES.json"
    assert_equal Native.digest, gem.spec.metadata.fetch("gpui_source_sha256")
    notices = File.join(@tmp, TARGET, "3.4", Native::NOTICES)
    assert_equal Digest::SHA256.file(notices).hexdigest, gem.spec.metadata.fetch("gpui_notices_sha256")
    assert_equal TARGET, gem.spec.platform.to_s
    assert_empty gem.spec.extensions
    assert_equal %w[3.4 4.0], Native.verify_package(gem, TARGET)
    assert_raises(RuntimeError) { Native.verify_package(gem, "x86_64-darwin") }
    assert_raises(RuntimeError) { Native.verify_package(gem, TARGET, Native::ABIS) }
    assert gem.spec.required_ruby_version.satisfied_by?(Gem::Version.new("4.0.1"))
    refute gem.spec.required_ruby_version.satisfied_by?(Gem::Version.new("4.1"))
    refute gem.spec.required_ruby_version.satisfied_by?(Gem::Version.new("3.3.9"))
  end

  def test_rejects_incomplete_stale_or_tampered_notices
    artifact("3.4")
    [{ missing: ["demo 1"] }, { packages: [] }, { cargo_lock_sha256: "wrong" },
     { target: "x86_64-apple-darwin" }].each do |untrusted|
      artifact("4.0", report: untrusted)
      assert_raises(RuntimeError) { package }
    end
    artifact("4.0", report: { packages: [{name: "other", version: "1", files: {"LICENSE" => "text"}}] })
    assert_raises(RuntimeError) { package }
    artifact("4.0")
    File.open(File.join(@tmp, TARGET, "4.0", "THIRD_PARTY_NOTICES.json"), "a") { |io| io << " " }
    assert_raises(RuntimeError) { package }
    artifact("3.4", report: {missing: ["demo 1"]})
    artifact("4.0", report: {missing: ["demo 1"]})
    assert_raises(RuntimeError) { package }
  end

  def test_rejects_unsupported_platforms_and_abis
    %w[riscv64-linux-musl riscv64-linux universal-darwin-25 x86_64-mingw32].each do |value|
      assert_raises(ArgumentError) { Native.platform(value) }
    end
    ["", "3.4,3.4", "4.0,3.4", "3.4,", "4.2"].each do |value|
      assert_raises(ArgumentError) { Native.abis(value) }
    end
  end

  def test_source_fallback
    spec = Native.spec
    assert_equal "ruby", spec.platform.to_s
    assert_equal ["ext/gpui/Cargo.toml"], spec.extensions
    %w[ext/gpui/Cargo.lock ext/gpui/src/lib.rs sig/gpui.rbs].each { |file| assert_includes spec.files, file }
    assert_empty spec.files.grep(/gpui_native\.(so|bundle)$/)
  end

  def test_linux_and_windows_headers
    path = File.join(@tmp, "gpui_native.so")
    bytes = "\x7fELF\x02\x01".b.ljust(64, "\0")
    bytes[16, 4] = [3, 62].pack("v2")
    File.binwrite(path, bytes)
    Native.check_binary(path, "x86_64-linux-gnu")
    assert_raises(RuntimeError) { Native.check_binary(path, "aarch64-linux-gnu") }
    assert_raises(RuntimeError) { Native.check_binary(path, "x64-mingw-ucrt") }
    File.binwrite(path, "MZ".ljust(60, "\0") + [64].pack("V") + "PE\0\0\x64\x86".b.ljust(24, "\0"))
    Native.check_binary(path, "x64-mingw-ucrt")
    assert_raises(RuntimeError) { Native.check_binary(path, TARGET) }
  end

  # allium:GPUI/MuslGems
  def test_musl_and_glibc_builds_are_told_apart
    path = File.join(@tmp, "gpui_native.so")
    { "x86_64" => 62, "aarch64" => 183 }.each do |cpu, machine|
      header = "\x7fELF\x02\x01".b.ljust(64, "\0")
      header[16, 4] = [3, machine].pack("v2")
      File.binwrite(path, header + "libc.musl-#{cpu}.so.1\0")
      Native.check_binary(path, "#{cpu}-linux-musl")
      assert_raises(RuntimeError) { Native.check_binary(path, "#{cpu}-linux-gnu") }
      File.binwrite(path, header + "libc.so.6\0")
      assert_raises(RuntimeError) { Native.check_binary(path, "#{cpu}-linux-musl") }
      assert_equal "#{cpu}-linux-musl", Native.platform("#{cpu}-linux-musl")
    end
    flags = ->(musl) { Native.build_environment({}, "/home/runner", "/build/cache", musl:).fetch("RUSTFLAGS") }
    assert_includes flags.call(true), "-C target-feature=-crt-static"
    refute_includes flags.call(false), "crt-static"
  end

  # allium:GPUI/WindowsArmGems
  def test_windows_on_arm
    path = File.join(@tmp, "gpui_native.so")
    File.binwrite(path, "MZ".ljust(60, "\0") + [64].pack("V") + "PE\0\0\x64\xAA".b.ljust(24, "\0"))
    Native.check_binary(path, "aarch64-mingw-ucrt")
    assert_raises(RuntimeError) { Native.check_binary(path, "x64-mingw-ucrt") }
    assert_equal "aarch64-mingw-ucrt", Native.platform("aarch64-mingw-ucrt")
    assert_equal %w[3.4 4.0 4.1], Native.required_abis("aarch64-mingw-ucrt")
    assert_equal Native::ABIS, Native.required_abis("x86_64-linux-musl")
  end

  def test_rejects_nonportable_darwin_install_names
    links = ["@rpath/gpui_native.bundle", "/usr/lib/libc++.1.dylib",
             "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit"]
    assert Native.verify_darwin_links(links, dylib: true)
    assert Native.verify_darwin_links(links.drop(1), dylib: false)
    ["/private/tmp/build.dylib", "/opt/homebrew/lib/ruby.dylib", "@rpath/other.dylib"].each do |path|
      assert_raises(RuntimeError) { Native.verify_darwin_links(links + [path], dylib: true) }
    end
    assert_raises(RuntimeError) { Native.verify_darwin_links(links.drop(1), dylib: true) }
  end

  def package
    Native.package(TARGET, "3.4,4.0", @tmp, output: @tmp)
  end
end
