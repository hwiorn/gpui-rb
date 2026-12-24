# frozen_string_literal: true

require "digest"
require "open3"
require "optparse"
require_relative "../lib/gpui/element_guide"

module ElementInventory
  module_function

  ROOT = File.expand_path("..", __dir__)
  BASELINES = {
    "Upstream" => "9dd66601bd7f6835a8d67265145b82b1c860cef63a8aa9a84759698aff77da9e",
    "gpui 0.3.0" => "0da7b6b4bac8ca97e285039cba7f96569612cff6176ef1bd332d6b349373855f"
  }.freeze

  def ast(path)
    inputs = Dir.glob("*.rs", base: path).sort.map { |file| File.expand_path(file, path) }
    raise ArgumentError, "expected elements directory: #{path}" unless inputs.include?(File.expand_path("mod.rs", path))

    out, err, status = Open3.capture3(
      "cargo", "run", "--locked", "--offline", "-j1", "--quiet",
      "--manifest-path", File.join(__dir__, "element_inventory/Cargo.toml"),
      "--target-dir", File.join(ROOT, ".omnia/packet/target"), "--", *inputs
    )
    raise "inventory failed: #{err}" unless status.success?

    out.lines(chomp: true)
  end

  def normalized(name)
    mod, owner, function = name.split("::")
    function ? [owner, function] : [mod, nil, owner]
  end

  def extra(upstream, crate)
    common = upstream.to_h { |name| [normalized(name), true] }
    crate.reject { |name| common.key?(normalized(name)) }
  end

  def verify_sha(text, label, names)
    sha = Digest::SHA256.hexdigest(names.join("\n") + "\n")
    unless text.scan(/#{Regexp.escape(label)} SHA-256: `([a-f0-9]{64})`/).flatten == [sha]
      raise ArgumentError, "#{label} SHA-256 mismatch: #{sha}"
    end
    sha
  end

  def verify(path, expected)
    found = GPUI::ElementGuide.read(path).to_h { |entry| [entry.qualified_name, entry.route] }
    missing = expected - found.keys
    extra = found.keys - expected
    unless missing.empty? && extra.empty?
      raise ArgumentError, "#{path}: missing #{missing.join(', ')}; unexpected #{extra.join(', ')}"
    end
    found
  end

  def run(argv)
    paths = {}
    parser = OptionParser.new do |opts|
      opts.banner = "Usage: ruby script/element_inventory.rb --upstream PATH --crate PATH"
      opts.on("--upstream PATH") { |path| paths[:upstream] = path }
      opts.on("--crate PATH") { |path| paths[:crate] = path }
    end
    parser.parse!(argv)
    raise ArgumentError, parser.to_s unless argv.empty? && paths.size == 2

    guide = File.join(ROOT, "docs/element-methods.md")
    text = File.read(guide)
    upstream = ast(paths.fetch(:upstream))
    crate = ast(paths.fetch(:crate))
    BASELINES.each do |label, sha|
      names = label == "Upstream" ? upstream : crate
      raise ArgumentError, "#{label} pinned inventory changed" unless verify_sha(text, label, names) == sha
      puts "#{label}: #{names.size} names, #{sha}"
    end
    puts "Upstream routes: #{verify(guide, upstream).values.tally}"
    unique = extra(upstream, crate)
    puts "Crate-only routes: #{verify(File.join(ROOT, 'docs/element-crate.md'), unique).values.tally}"
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    ElementInventory.run(ARGV)
  rescue ArgumentError, RuntimeError, SystemCallError, OptionParser::ParseError => e
    abort e.message
  end
end
