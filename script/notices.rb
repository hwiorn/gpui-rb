# frozen_string_literal: true
require "json"
require "digest"
require "open3"

module NativeNotices
  extend self
  ROOT = File.expand_path("../ext/gpui", __dir__)
  SOURCE = "registry+https://github.com/rust-lang/crates.io-index"
  LICENSE = /\A(?:licen[cs]e|copying)(?:[-_. ]|\z)/i
  NOTICE = /\A(?:notice|copyright)(?:[-_. ]|\z)/i

  def command(*args)
    output, error, status = Open3.capture3(*args, chdir: ROOT)
    raise "#{args.take(2).join(' ')} failed: #{error}" unless status.success?
    output
  end

  PINNED = File.expand_path("licenses", __dir__)
  SOURCES = JSON.parse(File.read(File.join(PINNED, "sources.json"))).freeze
  AUDIT = JSON.parse(File.read(File.join(PINNED, "attribution.json"))).freeze
  SPDX = "https://raw.githubusercontent.com/spdx/license-list-data/8ef412df51e71cd92dafdf837676973375627222/text/MIT.txt"

  def locked_checksum(key)
    name, version = key.split
    entries = File.read(File.join(ROOT, "Cargo.lock")).split("[[package]]")
    matches = entries.select do |body|
      body.include?(%(name = "#{name}")) && body.include?(%(version = "#{version}")) && body.include?(%(source = "#{SOURCE}"))
    end
    raise "unresolved lock entry: #{key}" unless matches.one?

    matches.first[/^checksum = "([a-f0-9]{64})"$/, 1] or raise "missing checksum: #{key}"
  end

  def host
    target = command("rustc", "-vV")[/^host: (\S+)$/, 1] or raise "missing Rust host"
    for_target(target)
  end

  def serialize(report)
    # json 2.7 and later versions pretty-print empty arrays differently.
    JSON.generate(report) + "\n"
  end

  def for_target(target)
    flags = %w[--offline --locked --color never]
    lock = File.join(ROOT, "Cargo.lock")
    digest = Digest::SHA256.file(lock).hexdigest
    meta = JSON.parse(command("cargo", "metadata", *flags, "--format-version", "1", "--filter-platform", target))
    tree = command("cargo", "tree", *flags, "--target", target, "--edges", "normal,build",
                   "--prefix", "none", "--format", "{p}").lines
    root = meta.fetch("packages").find { |p| p.fetch("id") == meta.fetch("resolve").fetch("root") }
    raise "unexpected native root" unless root && root["name"] == "gpui_native" &&
      tree.shift&.start_with?("gpui_native v#{root.fetch('version')} (")
    registry = File.join(ENV.fetch("CARGO_HOME") { File.expand_path("~/.cargo") }, "registry", "src")
    result = collect(meta.fetch("packages"), tree.join, registry)
    raise "Cargo.lock changed" unless digest == Digest::SHA256.file(lock).hexdigest
    result.merge("target" => target, "cargo_lock_sha256" => digest)
  end

  def collect(packages, tree, registry)
    entries = packages.group_by { |p| [p.fetch("name"), p.fetch("version")] }
    keys = tree.lines.map do |line|
      match = /\A([\w-]+) v([\w.+-]+)(?: \(proc-macro\))?(?: \(\*\))?\z/.match(line.chomp)
      raise "unexpected tree entry: #{line}" unless match
      match.captures
    end.uniq.sort
    raise "empty dependency list" if keys.empty?
    missing = []
    dependencies = keys.map do |key|
      matches = entries[key]
      raise "unresolved #{key.join(' ')}" unless matches&.one? && matches.first["source"] == SOURCE
      package = matches.first
      files = documents(package, registry)
      unless files.keys.any? { |name| LICENSE.match?(name) || name == package["license_file"] }
        missing << key.join(" ")
      end
      { "name" => key.first, "version" => key.last, "license" => package["license"], "files" => files }
    end
    { "packages" => dependencies, "missing" => missing }
  end

  def documents(package, registry)
    root = File.realpath(registry)
    dir = File.realpath(File.dirname(package.fetch("manifest_path")))
    source = File.dirname(dir)
    unless File.dirname(source) == root && File.basename(source).match?(/\Aindex\.crates\.io-[a-f0-9]+\z/) &&
           File.basename(dir) == "#{package.fetch('name')}-#{package.fetch('version')}"
      raise "unexpected registry path: #{dir}"
    end
    names = Dir.children(dir).grep(Regexp.union(LICENSE, NOTICE))
    names << package["license_file"] if package["license_file"]
    files = names.uniq.sort.to_h do |name|
      raise "unsafe license path: #{name}" unless /\A[\w.-][\w. -]*\z/.match?(name)
      path = File.join(dir, name)
      [name, read_text(path)]
    end
    unless files.keys.any? { |key| LICENSE.match?(key) || key == package["license_file"] }
      pin = SOURCES["#{package.fetch('name')} #{package.fetch('version')}"]
      files.merge!(pinned_files(dir, package, pin)) if pin
    end
    files
  end

  def pinned_files(dir, package, pin)
    vcs = JSON.parse(read_text(File.join(dir, ".cargo_vcs_info.json"))).fetch("git")
    unless !vcs["dirty"] && vcs.fetch("sha1") == pin.fetch("commit") &&
           package.fetch("repository") == pin.fetch("repository") && package.fetch("license") == pin.fetch("license")
      raise "license provenance mismatch: #{package.fetch('name')}"
    end
    files = {}
    provenance = "#{pin.fetch('repository')} @ #{pin.fetch('commit')} #{pin['path'] || 'Cargo.toml'}"
    if pin.key?("spdx")
      raise "not an MIT release" unless pin.fetch("license").split(/ OR |\//).include?("MIT")
      files["LICENSE-MIT"] = verified_text(pin.fetch("spdx"))
      key = "#{package.fetch('name')} #{package.fetch('version')}"
      audit = AUDIT.fetch(key)
      checksum = locked_checksum(key)
      unless audit.fetch("commit") == vcs.fetch("sha1") && audit.fetch("crate_sha256") == checksum
        raise "attribution mismatch: #{key}"
      end
      notice = pin["notice"] || audit["notice"]
      files["NOTICE-upstream"] = verified_text(notice) if notice
      archive = "#{package.fetch('name')}-#{package.fetch('version')}.crate"
      provenance += "\nhttps://static.crates.io/crates/#{package.fetch('name')}/#{archive} SHA-256 #{checksum}"
      provenance += "\n#{audit.fetch('verification')}: #{audit.fetch('manifest')} SHA-256 #{audit.fetch('manifest_sha256')}"
      provenance += "\nMIT permission and disclaimer from #{SPDX}."
      provenance += if audit["notice"]
        match = audit.fetch("source_match")
        "\nCopyright lines from published src/*.rs; recorded Git commit unavailable for independent comparison." \
          "\nIdentical #{match.fetch('members')} files at a different revision: " \
          "#{pin.fetch('repository')}/tree/#{match.fetch('commit')}/#{match.fetch('directory')}"
      else
        "\nNo copyright attribution found in the published crate; upstream attribution review required."
      end
    else
      files["LICENSE-upstream"] = verified_text(pin.fetch("sha256"))
    end
    files["NOTICE-provenance"] = provenance
    files
  end

  def verified_text(hash)
    raise "invalid digest" unless /\A[a-f0-9]{64}\z/.match?(hash)
    text = read_text(File.join(PINNED, "#{hash}.txt"))
    raise "altered license text" unless Digest::SHA256.hexdigest(text) == hash
    text
  end

  def read_text(path)
    stat = File.lstat(path)
    raise "unsafe license file: #{path}" unless stat.file? && stat.size.between?(1, 2**20)
    text = File.binread(path).force_encoding("UTF-8")
    raise "invalid text: #{path}" unless text.valid_encoding? && !text.include?("\0") && !text.strip.empty?
    text
  end
end

if $PROGRAM_NAME == __FILE__
  abort "usage: ruby script/notices.rb" unless ARGV.empty?
  report = NativeNotices.host
  print NativeNotices.serialize(report)
  unless report["missing"].empty?
    warn "Missing license text: #{report['missing'].join(', ')}"
    exit 2
  end
end
