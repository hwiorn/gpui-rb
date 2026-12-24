# frozen_string_literal: true

require "rubygems/package"
require "zlib"
require_relative "notices"

# Check downloaded releases without extracting or executing them.
module Attribution
  module_function

  def contents(archive)
    Zlib::GzipReader.open(archive) do |gzip|
      Gem::Package::TarReader.new(gzip) do |tar|
        tar.each do |entry|
          next unless entry.file?

          _, path = entry.full_name.split("/", 2)
          yield path, entry
        end
      end
    end
  end

  def check(key, directory, git: false)
    pin = NativeNotices::SOURCES.fetch(key)
    audit = NativeNotices::AUDIT.fetch(key)
    archive = File.join(directory, "#{key.tr(' ', '-')}.crate")
    checksum = Digest::SHA256.file(archive).hexdigest
    unless checksum == NativeNotices.locked_checksum(key) && checksum == audit.fetch("crate_sha256")
      raise "checksum mismatch: #{key}"
    end

    files = {}
    sources = {}
    headers = []
    contents(archive) do |path, entry|
      if !path.end_with?(".rs") && path.match?(%r{(?:\A|/)(?:licen[cs]e|copying|notice|copyright)(?:[-_. ]|\z)}i)
        raise "unreviewed notice in #{key}: #{path}"
      end
      text = entry.read.to_s
      files[path] = text if %w[Cargo.toml.orig .cargo_vcs_info.json].include?(path)
      if git && audit["source_match"] && !%w[Cargo.toml .cargo_vcs_info.json].include?(path)
        sources[path == "Cargo.toml.orig" ? "Cargo.toml" : path] = text
      end
      headers.concat(text.lines.grep(%r{\A// Copyright }i)) if path.end_with?(".rs")
    end
    vcs = JSON.parse(files.fetch(".cargo_vcs_info.json")).fetch("git")
    unless !vcs["dirty"] && vcs.fetch("sha1") == audit.fetch("commit") && vcs.fetch("sha1") == pin.fetch("commit")
      raise "commit mismatch: #{key}"
    end
    manifest = files.fetch("Cargo.toml.orig")
    raise "manifest mismatch: #{key}" unless Digest::SHA256.hexdigest(manifest) == audit.fetch("manifest_sha256")

    expected = audit["notice"] ? NativeNotices.verified_text(audit.fetch("notice")).b : ""
    raise "unexpected source header: #{key}" unless headers.uniq.sort.join == expected

    check_git(directory, audit, pin, manifest) if git && audit.fetch("verification") == "git-manifest"
    check_source_match(directory, audit.fetch("source_match"), sources) if git && audit["source_match"]
    key
  end

  def check_source_match(directory, reference, published)
    raise "unexpected release file count" unless published.size == reference.fetch("members")

    archive = File.join(directory, "#{reference.fetch('commit')}.tar.gz")
    prefix = "#{reference.fetch('directory')}/"
    found = {}
    contents(archive) do |path, entry|
      next unless path.start_with?(prefix)

      name = path.delete_prefix(prefix)
      raise "duplicate source: #{name}" if found.key?(name)

      found[name] = entry.read
    end
    raise "Git sources mismatch: #{archive}" unless found == published
  end

  def check_git(directory, audit, pin, manifest)
    archive = File.join(directory, "#{pin.fetch('commit')}.tar.gz")
    found = {}
    contents(archive) do |path, entry|
      next unless path == audit.fetch("manifest") || NativeNotices::LICENSE.match?(path) || NativeNotices::NOTICE.match?(path)

      raise "duplicate document: #{path}" if found.key?(path)
      found[path] = entry.read
    end
    expected = { audit.fetch("manifest") => manifest }
    expected[pin.fetch("path")] = NativeNotices.verified_text(pin.fetch("notice")).b if pin["notice"]
    raise "Git documents mismatch: #{archive}" unless found == expected
  end
end

if $PROGRAM_NAME == __FILE__
  compare_git = ARGV.delete("--git")
  abort "usage: ruby script/attribution.rb [--git] DIRECTORY" unless ARGV.one?
  NativeNotices::AUDIT.each do |key, audit|
    Attribution.check(key, ARGV.first, git: compare_git)
    status = compare_git ? audit.fetch("verification") : "crate-only"
    result = "#{key}: #{status} #{audit.fetch('commit')}"
    if compare_git && (match = audit["source_match"])
      result += "; identical contents: #{match.fetch('members')} files at #{match.fetch('commit')}"
    end
    puts result
  end
end
