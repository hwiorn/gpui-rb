# frozen_string_literal: true

require "digest"
require "json"
require "open3"
require "tmpdir"

# Combines the shipped CLI with the actual extension when one is available.
# Never start gpui.run here: the CLI's --inspect route captures the window group.
installed = ARGV.first == "--installed" && ARGV.length == 2
upstream = ARGV.first == "--upstream" && ARGV.length == 2
native = installed || ARGV == ["--native"]
unless native || upstream || ARGV.empty?
  abort "usage: ruby test/ports_verify.rb [--native | --installed INSTALL_DIR | --upstream EXAMPLES_DIR]"
end

if installed
  prefix = File.realpath(ARGV.last)
  require "gpui"
  require "gpui/gpui_native"
  root = File.realpath(Gem.loaded_specs.fetch("gpui").full_gem_path)
  cli = File.join(prefix, "bin", "gpui")
  abort "wrong gpui installation" unless root.start_with?(prefix + "/")
  %W[gpui.rb gpui_native.#{RbConfig::CONFIG.fetch('DLEXT')}].each do |file|
    paths = $LOADED_FEATURES.select { |feature| File.basename(feature) == file }
    abort "unexpected installed #{file}: #{paths}" unless paths.one? && File.realpath(paths.first).start_with?(prefix + "/")
  end
else
  root = File.expand_path("..", __dir__)
  cli = File.join(root, "bin", "gpui")
  if native
    require_relative "../lib/gpui"
    GPUI.const_get(:Checkout).load_native
  end
end

catalog = JSON.parse(File.read(File.join(root, "examples", "catalog.json")))
official = catalog.fetch("official")
community = catalog.fetch("community")
abort "missing catalog entries" unless official.size == 47 && community.size == 4
if upstream
  examples = File.realpath(ARGV.last)
  targets = Dir.glob("**/*.rs", base: examples).select do |path|
    File.read(File.join(examples, path)).match?(/^\s*(?:(?:pub|async)\s+)*fn main\s*\(/)
  end
  abort "upstream entrypoints changed" unless targets.sort == official.map { |entry| entry.fetch("upstream") }.sort
  # Only test harness calls changed in the second reviewed snapshot. Match
  # the complete set, not independent per-file alternatives from mixed trees.
  pinned = official.to_h { |entry| [entry.fetch("upstream"), entry.fetch("sha256")] }
  snapshots = {
    catalog.fetch("gpui_revision") => pinned,
    "31cacde40a5e4c84bbf139c23b159c8cd85ac0da" => pinned.merge(
      "animation.rs" => "6c7ebaba3dbad36728e35c0670574697ca4d417a4c4af363566803bee224715f",
      "input.rs" => "5a86982525cc38ec21e5b282332ab49f8964b8fd0deadcda3488d9cf4ba2f46f"
    )
  }
  hashes = targets.to_h { |file| [file, Digest::SHA256.file(File.join(examples, file)).hexdigest] }
  revision = snapshots.key(hashes)
  abort "upstream examples differ from all audited snapshots" unless revision
  puts "Upstream example entry points verified (#{revision})"
end

assets = catalog.fetch("assets")
files = Dir.glob("examples/gpui/media/*", base: root)
abort "media inventory mismatch" unless assets.keys.sort == files.sort && files.size == 41
assets.each do |path, digest|
  abort "asset changed: #{path}" unless Digest::SHA256.file(File.join(root, path)).hexdigest == digest
end

names = official.map { |entry| "gpui/#{entry.fetch('name')}" } +
        community.map { |entry| "awesome_gpui/#{entry.fetch('name')}" }
total = 0
Dir.mktmpdir do |dir|
  command = lambda do |*args|
    out, err, result = Open3.capture3(RbConfig.ruby, cli, *args, chdir: dir)
    abort "gpui #{args.join(' ')} failed: #{err}" unless result.success?
    out
  end
  demos = Dir.glob("examples/native_*.rb", base: root).sort.map do |path|
    "native/#{File.basename(path, ".rb").delete_prefix("native_")}"
  end
  abort "expected 13 native demos" unless demos.size == 13
  listed = command.call("examples").lines.map { |line| line.split.first }
  abort "unexpected CLI catalog" unless listed == names + demos
  abort "unexpected native group" unless command.call("examples", "native").lines.map { |line| line.split.first } == demos
  names.each do |id|
    frames = JSON.parse(command.call("example", "--inspect", id))
    frames = [frames] unless frames.is_a?(Array)
    abort "empty window group: #{id}" if frames.empty?
    frames.each do |frame|
      abort "missing layout: #{id}" unless frame.fetch("kind") == "root" && frame.fetch("children").any?
      if native
        begin
          GPUI.send(:native_validate, JSON.generate(frame))
        rescue ArgumentError => error
          abort "invalid native frame for #{id}: #{error.message}"
        end
      end
      total += 1
    end
  end
end
puts "#{official.size} official + #{community.size} community examples, #{assets.size} assets, #{total} #{native ? 'native' : 'JSON'} window frames"
