# frozen_string_literal: true
require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "../script/notices"

class NoticesTest < Minitest::Test
  def test_report_has_no_version_specific_empty_array_whitespace
    assert_equal "{\"missing\":[]}\n", NativeNotices.serialize("missing" => [])
  end

  def setup
    @dir = Dir.mktmpdir("registry-", __dir__)
    @package = File.join(@dir, "index.crates.io-1234", "demo-1.0.0")
    FileUtils.mkdir_p(@package)
    @manifest = File.join(@package, "Cargo.toml")
    File.write(@manifest, "")
    @meta = {
      "name" => "demo", "version" => "1.0.0", "license" => "MIT",
      "source" => "registry+https://github.com/rust-lang/crates.io-index",
      "manifest_path" => @manifest
    }
  end

  def teardown
    FileUtils.remove_entry_secure(@dir)
  end

  def report(tree = "demo v1.0.0 (proc-macro)\ndemo v1.0.0 (*)\n")
    NativeNotices.collect([@meta], tree, @dir)
  end

  def test_reports_and_deduplicates_missing
    File.write(File.join(@package, "NOTICE"), "copyright")
    assert_equal ["demo 1.0.0"], report.fetch("missing")
    assert_equal 1, report.fetch("packages").size
  end

  def test_stable_order_and_bytes
    File.write(File.join(@package, "NOTICE.txt"), "notice")
    File.write(File.join(@package, "LICENSE-MIT"), "license")
    value = report
    assert_empty value.fetch("missing")
    files = value.fetch("packages").first.fetch("files")
    assert_equal ["LICENSE-MIT", "NOTICE.txt"], files.keys
    assert_equal "license", files.fetch("LICENSE-MIT")
    refute_includes JSON.generate(value), @dir
    assert_equal value, report("demo v1.0.0")
  end

  def test_rejects_escape_and_empty_license
    external = File.join(@dir, "external")
    File.write(external, "protected")
    @meta["license_file"] = "../../external"
    assert_raises(RuntimeError) { report }
    @meta.delete("license_file")
    path = File.join(@package, "LICENSE")
    File.symlink(external, path)
    assert_raises(RuntimeError) { report }
    File.unlink(path)
    File.write(path, "")
    assert_raises(RuntimeError) { report }
  end

  def test_rejects_wrong_source_and_tree
    assert_raises(RuntimeError) { report("demo v1.1.0") }
    assert_raises(RuntimeError) { report("") }
    @meta["source"] = "git+https://invalid.example/"
    assert_raises(RuntimeError) { report }
  end
end

class NoticesTest
  # allium:GPUI/NativeNotices
  def test_macos_font_backend_includes_its_pinned_license_and_notice
    name = "objc2-core-text"
    @meta.merge!("name" => name, "version" => "0.3.2", "repository" => "https://github.com/madsmtm/objc2",
                 "license" => "Zlib OR Apache-2.0 OR MIT")
    dir = File.join(File.dirname(@package), "#{name}-0.3.2")
    File.rename(@package, dir)
    @meta["manifest_path"] = File.join(dir, "Cargo.toml")
    vcs = File.join(dir, ".cargo_vcs_info.json")
    File.write(vcs, JSON.generate(git: {sha1: "7b1abfd750a2cacaea71d6a56ecfb83cb7de560b"}))
    result = report("#{name} v0.3.2")
    assert_empty result.fetch("missing")
    files = result.fetch("packages").first.fetch("files")
    assert_includes files.fetch("LICENSE-MIT"), "Permission is hereby granted"
    refute_empty files.fetch("NOTICE-upstream")
    assert_includes files.fetch("NOTICE-provenance"), "upstream attribution review required"
  end

  def test_pinned_license_matches_release
    @meta.merge!("license" => "MIT OR Apache-2.0", "name" => "accesskit", "version" => "0.24.1", "repository" => "https://github.com/AccessKit/accesskit")
    dir = File.join(File.dirname(@package), "accesskit-0.24.1")
    File.rename(@package, dir)
    @meta["manifest_path"] = File.join(dir, "Cargo.toml")
    vcs = File.join(dir, ".cargo_vcs_info.json")
    File.write(vcs, JSON.generate(git: {sha1: "a55d3e1a18bb9ef0e4bccc9083fb13c3e0ad8969"}))
    result = report("accesskit v0.24.1")
    assert_empty result["missing"]
    assert_includes result["packages"].first["files"].values.join, "Permission is hereby granted"
    File.write(vcs, JSON.generate(git: {sha1: "0" * 40}))
    assert_raises(RuntimeError) { report("accesskit v0.24.1") }
  end
end

class NoticesTest
  def test_pinned_files_integrity
    hashes = NativeNotices::SOURCES.values.flat_map { |pin| pin.values_at("sha256", "spdx", "notice") }.compact.uniq
    hashes.each { |hash| refute_empty NativeNotices.verified_text(hash) }
    assert_raises(RuntimeError) { NativeNotices.verified_text("../invalid") }
  end
end
