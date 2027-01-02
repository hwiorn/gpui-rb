# frozen_string_literal: true
require "rubygems/package"
require "digest"
require "fileutils"
require "json"
require "open3"
require "tmpdir"
require_relative "notices"

module Native
  extend self
  ABIS = %w[3.2 3.3 3.4 4.0 4.1].freeze
  TRIPLES = {
    "arm64-darwin" => "aarch64-apple-darwin", "x86_64-darwin" => "x86_64-apple-darwin",
    "x86_64-linux-gnu" => "x86_64-unknown-linux-gnu", "aarch64-linux-gnu" => "aarch64-unknown-linux-gnu",
    "x86_64-linux-musl" => "x86_64-unknown-linux-musl", "aarch64-linux-musl" => "aarch64-unknown-linux-musl",
    "x64-mingw-ucrt" => "x86_64-pc-windows-gnu", "aarch64-mingw-ucrt" => "aarch64-pc-windows-gnullvm"
  }.freeze
  TARGETS = TRIPLES.keys.freeze
  NOTICES = "THIRD_PARTY_NOTICES.json"
  INSTALL_NAME = "@rpath/gpui_native.bundle"

  def validate_notices(report, target)
    unless report.is_a?(Hash) && report["target"] == TRIPLES.fetch(target) &&
           report["cargo_lock_sha256"] == Digest::SHA256.file("ext/gpui/Cargo.lock").hexdigest
      raise "incorrect dependency notice target or lock digest"
    end
    packages = report["packages"]
    unless report["missing"] == [] && packages.is_a?(Array) && !packages.empty? && packages.all? { |pkg|
      pkg.is_a?(Hash) && pkg["name"].is_a?(String) && pkg["version"].is_a?(String) &&
        pkg["files"].is_a?(Hash) && !pkg["files"].empty? &&
        pkg["files"].values.all? { |text| text.is_a?(String) && !text.strip.empty? }
    }
      raise "incomplete dependency notices: #{report['missing'].inspect}"
    end
  end

  def platform(value = Gem::Platform.local.to_s)
    target = value.sub(/-darwin-\d+\z/, "-darwin").sub(/-linux\z/, "-linux-gnu")
    raise ArgumentError, "unsupported platform #{value}" unless TARGETS.include?(target)
    target
  end

  # Windows on ARM has had official Ruby builds since 3.4.
  def required_abis(target) = target == "aarch64-mingw-ucrt" ? ABIS.drop_while { |abi| abi != "3.4" } : ABIS

  def abis(list)
    parts = list.split(",", -1)
    raise ArgumentError, "expected contiguous supported ABIs" if parts.empty? || !ABIS.each_cons(parts.size).include?(parts)
    parts
  end

  def spec
    Gem::Specification.load("gpui.gemspec") or raise "run from project root"
  end

  def digest
    sha = Digest::SHA256.new
    (spec.files + ["gpui.gemspec"]).sort.each do |file|
      sha << file << "\0" << Digest::SHA256.file(file).digest
    end
    sha.hexdigest
  end

  def build_environment(env = ENV, home = Dir.home, cargo = env.fetch("CARGO_HOME", File.join(home, ".cargo")),
                        musl: RUBY_PLATFORM.include?("musl"))
    # RubyGems appends its rb_sys configuration using RUSTFLAGS. An encoded
    # override would silently discard both that configuration and the remaps.
    raise "unset CARGO_ENCODED_RUSTFLAGS for gem builds" if env.key?("CARGO_ENCODED_RUSTFLAGS")
    flags = [env["RUSTFLAGS"]].compact
    # Rust links musl statically by default, which cannot produce a loadable extension.
    flags << "-C target-feature=-crt-static" if musl
    {home => "home", File.expand_path(cargo) => "cargo", Dir.pwd => "project"}.each do |path, label|
      raise "build paths must not contain spaces" if path.match?(/\s/)
      flags << "--remap-path-prefix=#{path}=/build/#{label}"
    end
    {"RUSTFLAGS" => flags.join(" ")}
  end

  def check_private_paths(binary, roots = [Dir.home, Dir.pwd, ENV["CARGO_HOME"]].compact)
    contents = File.binread(binary)
    roots.each do |root|
      at = contents.index("#{File.expand_path(root)}/".b) or next
      raise "extension contains a private build path: #{contents.byteslice(at, 200)[/\A[\x21-\x7e]+/n]}"
    end
  end

  def compile
    raise "CRuby required" unless RUBY_ENGINE == "ruby"
    source_digest = digest
    abi = abis(RUBY_VERSION.split(".").first(2).join(".")).first
    dir = File.expand_path("native/#{platform}/#{abi}")
    FileUtils.mkdir_p(dir)
    Dir.mktmpdir do |stage|
      stage = File.realpath(stage)
      source = File.join(stage, spec.file_name)
      system("gem", "build", "gpui.gemspec", "--output", source, exception: true)
      system(build_environment, "gem", "install", "--ignore-dependencies", "--local", "--no-document",
             "--install-dir", stage, source, exception: true)
      binary = "gpui_native.#{RbConfig::CONFIG.fetch('DLEXT')}"
      matches = Dir[File.join(stage, "extensions", "**", "gpui", binary)]
      raise "expected one compiled extension" unless matches.one?
      built = matches.first
      check_binary(built, platform)
      prepare_darwin(built) if platform.end_with?("-darwin")
      check_private_paths(built)
      report = NativeNotices.host
      validate_notices(report, platform)
      notices = NativeNotices.serialize(report)
      raise "source changed while compiling" unless digest == source_digest
      FileUtils.cp(built, dir)
      File.binwrite(File.join(dir, NOTICES), notices)
      manifest = { platform: platform, abi: abi, source: source_digest, sha256: Digest::SHA256.file(built).hexdigest,
                   notices: Digest::SHA256.hexdigest(notices) }
      File.write(File.join(dir, "manifest.json"), JSON.generate(manifest))
    end
  end

  def prepare_darwin(path)
    # Cargo otherwise records its temporary build directory as the dylib ID.
    if File.binread(path, 16).unpack1("@12V") == 6
      system("install_name_tool", "-id", INSTALL_NAME, path, exception: true)
    end
    system("codesign", "--force", "--sign", "-", "--timestamp=none", path, exception: true)
    audit_darwin(path)
  end

  def audit_darwin(path)
    system("codesign", "--verify", "--strict", path, exception: true)
    output, error, status = Open3.capture3("otool", "-L", path)
    raise "otool failed: #{error}" unless status.success?
    links = output.lines.drop(1).map { |line| line.strip.split(" (compatibility version", 2).first }
    verify_darwin_links(links, dylib: File.binread(path, 16).unpack1("@12V") == 6)
  end

  def verify_darwin_links(links, dylib:)
    if dylib && links.first != INSTALL_NAME
      raise "unexpected library ID: #{links.first}"
    end
    dependencies = dylib ? links.drop(1) : links
    raise "no platform dependencies found" if dependencies.empty?
    dependencies.each do |path|
      unless path.start_with?("/System/Library/", "/usr/lib/") && !path.split("/").include?("..")
        raise "non-system library dependency: #{path}"
      end
    end
    true
  end

  def check_binary(path, target)
    raise "invalid binary #{path}" unless File.file?(path) && !File.symlink?(path) && File.size(path) >= 64
    header = File.binread(path, 64)
    valid = case target
            when /-darwin$/
              cpu = target.start_with?("arm64") ? 0x0100000c : 0x01000007
              magic, type, _, kind = header.unpack("V4")
              magic == 0xfeedfacf && type == cpu && [6, 8].include?(kind)
            when /-linux-(gnu|musl)$/
              machine = target.start_with?("aarch64") ? 183 : 62
              header.start_with?("\x7fELF\x02\x01") && header.unpack("@16v2") == [3, machine] &&
                File.binread(path).include?("libc.musl-") == target.end_with?("musl")
            when /-mingw-ucrt$/
              machine = target.start_with?("aarch64") ? 0xaa64 : 0x8664
              offset = header.unpack1("@60V")
              header.start_with?("MZ") && offset + 24 <= File.size(path) &&
                File.binread(path, 6, offset) == "PE\0\0".b + [machine].pack("v")
            end
    raise "wrong format or architecture: #{path}" unless valid
  end

  def bounds(versions)
    [">= #{versions.first}", "< #{versions.last.succ}"]
  end

  def shared_files
    spec.files.reject { |file| file.start_with?("ext/") && !file.end_with?("LICENSE-APACHE") }
  end

  def verify_package(package, target, expected = nil)
    package.verify
    gem = package.spec
    raise "unexpected platform" unless TARGETS.include?(target) && gem.platform.to_s == target
    raise "wrong gem" unless gem.version == spec.version && gem.name == spec.name && gem.extensions.empty?
    raise "wrong source digest" unless gem.metadata["gpui_source_sha256"] == digest
    raise "invalid notice digest" unless /\A[0-9a-f]{64}\z/.match?(gem.metadata["gpui_notices_sha256"])
    ext = target.end_with?("darwin") ? "bundle" : "so"
    binaries = package.contents.grep(%r{\Alib/gpui/[^/]+/gpui_native\.#{ext}\z}).sort
    versions = abis(binaries.map { |f| f.split("/")[2] }.join(","))
    raise "wrong ABI set" if expected && versions != expected
    raise "incorrect version bounds" unless gem.required_ruby_version == Gem::Requirement.new(*bounds(versions))
    files = (shared_files + binaries + ["lib/gpui/gpui_native.rb", NOTICES]).sort
    raise "unexpected gem contents" unless package.contents.sort == files
    versions
  end

  def package(target, list, root = "native", output: "pkg")
    raise ArgumentError, "unknown target" unless TARGETS.include?(target)
    versions = abis(list)
    gem = spec.dup
    gem.platform = target
    gem.extensions = []
    gem.required_ruby_version = bounds(versions)
    gem.files = shared_files
    source_digest = digest
    hashes = []
    output = File.expand_path(output)
    FileUtils.mkdir_p(output)
    Dir.mktmpdir do |stage|
      stage = File.realpath(stage)
      copy = lambda do |source, dest|
        path = File.join(stage, dest)
        FileUtils.mkdir_p(File.dirname(path))
        FileUtils.cp(source, path)
      end
      gem.files.each { |file| copy.call(file, file) }
      versions.each do |abi|
        dir = File.join(root, target, abi)
        name = "gpui_native.#{target.end_with?('darwin') ? 'bundle' : 'so'}"
        binary = File.join(dir, name)
        notices = File.join(dir, NOTICES)
        raise "invalid notice artifact" unless File.file?(notices) && !File.symlink?(notices)
        text = File.binread(notices)
        validate_notices(JSON.parse(text), target)
        notice_digest = Digest::SHA256.hexdigest(text)
        staged = File.join(stage, NOTICES)
        if abi == versions.first
          File.binwrite(staged, text)
          gem.files << NOTICES
          gem.metadata = gem.metadata.merge("gpui_source_sha256" => source_digest, "gpui_notices_sha256" => notice_digest)
        elsif notice_digest != Digest::SHA256.file(staged).hexdigest
          raise "inconsistent dependency notices for #{target}"
        end
        metadata = JSON.parse(File.read(File.join(dir, "manifest.json")))
        expected = { "platform" => target, "abi" => abi, "source" => source_digest,
                     "sha256" => Digest::SHA256.file(binary).hexdigest, "notices" => notice_digest }
        raise "mismatched artifact #{dir}" unless metadata == expected && File.size?(binary)
        check_binary(binary, target)
        raise "identical binaries for different ABIs" if hashes.include?(expected["sha256"])
        hashes << expected["sha256"]
        path = "lib/gpui/#{abi}/#{name}"
        copy.call(binary, path)
        raise "binary changed while staging" unless Digest::SHA256.file(File.join(stage, path)).hexdigest == hashes.last
        gem.files << path
      end
      loader = "lib/gpui/gpui_native.rb"
      File.write(File.join(stage, loader), <<~'RUBY')
        raise LoadError, "GPUI native gems require CRuby" unless RUBY_ENGINE == "ruby"
        require_relative "#{RUBY_VERSION.split('.').first(2).join('.')}/gpui_native"
      RUBY
      gem.files << loader
      raise "source changed while packaging" unless source_digest == digest
      file = Dir.chdir(stage) { Gem::Package.build(gem) }
      built = File.join(stage, file)
      verify_package(Gem::Package.new(built), target, versions)
      FileUtils.mv(built, output)
      File.join(output, file)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  case ARGV
  in ["check-host", platform, abi]
    actual = RUBY_VERSION.split(".").first(2).join(".")
    unless RUBY_ENGINE == "ruby" && Native.platform == platform && actual == abi && Native::ABIS.include?(abi)
      abort "runner mismatch: expected #{platform} CRuby #{abi}, got #{Gem::Platform.local} #{RUBY_ENGINE} #{RUBY_VERSION}"
    end
  in ["compile"] then Native.compile
  in ["package", target] then Native.package(target, Native.required_abis(target).join(","))
  in ["package", target, list] then Native.package(target, list)
  else abort "usage: ruby script/native.rb check-host PLATFORM ABI | compile | package PLATFORM [ABI,ABI...]"
  end
end
