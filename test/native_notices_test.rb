# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "../script/notices"

class NativeNoticesTest < Minitest::Test
  def test_exact_audit_set_and_locked_archives
    releases = NativeNotices::SOURCES.select { |_, pin| pin["spdx"] }
    assert_equal 17, releases.size
    assert_equal releases.keys.sort, NativeNotices::AUDIT.keys.sort
    releases.each do |key, pin|
      record = NativeNotices::AUDIT.fetch(key)
      assert_equal pin.fetch("commit"), record.fetch("commit")
      assert_equal record.fetch("crate_sha256"), NativeNotices.locked_checksum(key)
      assert_match(/\A[a-f0-9]{64}\z/, record.fetch("manifest_sha256"))
      assert_equal key.start_with?("pathfinder_geometry") ? "crate-only" : "git-manifest", record.fetch("verification")
    end
  end

  def test_provenance_preserves_actual_headers_and_leaves_other_owners_unassigned
    NativeNotices::SOURCES.each do |key, pin|
      next unless pin["spdx"]

      Dir.mktmpdir do |dir|
        File.write(File.join(dir, ".cargo_vcs_info.json"), JSON.generate(git: {sha1: pin.fetch("commit")}))
        name, version = key.split
        files = NativeNotices.pinned_files(dir, pin.merge("name" => name, "version" => version), pin)
        assert_includes files.fetch("NOTICE-provenance"), NativeNotices.locked_checksum(key)
        if name == "pathfinder_geometry"
          [2019, 2020].each do |year|
            assert_includes files.fetch("NOTICE-upstream"), "Copyright © #{year} The Pathfinder Project Developers."
          end
          provenance = files.fetch("NOTICE-provenance")
          assert_includes provenance, "crate-only"
          assert_includes provenance, "1cd5966d3d7c3d395b6886d1ed63eb7b306f9be3"
          assert_includes provenance, "10 files"
          assert_includes provenance, "different revision"
        else
          assert_includes files.fetch("NOTICE-provenance"), "upstream attribution review required"
          refute_includes files.values.join, "Copyright (c) <"
        end
      end
    end
  end

  def test_invalid_archive_rejected_before_unpacking
    require_relative "../script/attribution"
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "seahash-4.1.0.crate"), "altered data")
      error = assert_raises(RuntimeError) { Attribution.check("seahash 4.1.0", dir) }
      assert_match(/checksum mismatch/, error.message)
    end
  end

  def test_source_match_requires_exact_file_set_and_never_changes_recorded_commit
    require_relative "../script/attribution"

    key = "pathfinder_geometry 0.5.1"
    record = NativeNotices::AUDIT.fetch(key)
    reference = record.fetch("source_match")
    refute_equal reference.fetch("commit"), record.fetch("commit")
    assert_equal 10, reference.fetch("members")
    published = { "Cargo.toml" => "original", "src/lib.rs" => "source" }
    Dir.mktmpdir do |dir|
      changed = published.merge("src/lib.rs" => "changes")
      extra = published.merge("src/ignored.rs" => "not published")
      [changed, extra, { "Cargo.toml" => "original" }, published].each do |copy|
        path = File.join(dir, "#{reference.fetch('commit')}.tar.gz")
        write_snapshot(path, copy)
        if copy == published
          Attribution.check_source_match(dir, reference.merge("members" => 2), published)
        else
          error = assert_raises(RuntimeError) { Attribution.check_source_match(dir, reference.merge("members" => 2), published) }
          assert_match(/Git sources mismatch/, error.message)
        end
      end
      error = assert_raises(RuntimeError) { Attribution.check_source_match(dir, reference, published) }
      assert_match(/file count/, error.message)
    end
  end

  private

  def write_snapshot(path, files)
    require "stringio"
    buffer = StringIO.new("".b)
    Gem::Package::TarWriter.new(buffer) do |tar|
      tar.add_file_simple("project/other/README", 0o644, 5) { |io| io.write("other") }
      files.each do |name, text|
        path_in_repo = "geometry/#{name}"
        tar.add_file_simple("project/#{path_in_repo}", 0o644, text.bytesize) { |io| io.write(text) }
      end
    end
    Zlib::GzipWriter.open(path) { |gzip| gzip.write(buffer.string) }
  end
end
