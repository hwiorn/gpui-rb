# frozen_string_literal: true

require "digest"
require "optparse"
require "rbs"
require_relative "../lib/gpui"

# The human classification lives in docs/elements.md. The checks below only
# establish the evidence named there, not the visual behavior of a renderer.
module ElementAudit
  MODULES = %w[anchored animation canvas container_query deferred div image_cache img
               interactivity list surface svg text uniform_list].freeze
  LEVELS = %w[direct partial internal missing].freeze
  DOCUMENT = File.expand_path("../docs/elements.md", __dir__)
  SOURCES = {
    upstream: {
      "6cd0d2b202966282e1628e5161a6ae0d50210d8e284ad1e4f7d0a21413fe4f7d" => "6aa42c98805f7eddafad72376316d0c75cbb0975",
      "8d1dfad593ef27f1730661f74793132283570dd9f0cf5bf6a2fbf322ee302b1d" => "3a887c8b1ecff68d0783a5383626f877ffda44fb"
    }.freeze,
    crate: { "bb9c9cbec849ba7467b6f6140817b1b0bd1cac6f08ee7a524f44adedd8e2c874" => "gpui 0.3.0" }.freeze
  }.freeze
  ROOT = File.expand_path("..", __dir__)
  module_function

  def check_names!(name, actual, expected)
    return if actual.sort == expected.sort

    abort "#{name}: expected #{expected.sort.join(', ')}; got #{actual.sort.join(', ')}"
  end

  def inventory(doc)
    groups = doc.scan(/^- \*\*(\w+)\*\* — (.+)$/)
    check_names!("Type inventory", groups.map(&:first), MODULES)
    by_module = groups.to_h.transform_values { |line| line.scan(/`(\w+)`/).flatten }
    names = by_module.values.flatten
    unless names.size == 56 && names.uniq.size == 56 && by_module.values.none?(&:empty?)
      abort "Expected 56 distinct public type declarations across the element modules"
    end
    by_module
  end

  def check_source!(kind, folder)
    expected = kind == :crate ? MODULES - ["interactivity"] : MODULES
    names = File.read(File.join(folder, "mod.rs")).scan(/^pub use (\w+)::\*;/).flatten
    check_names!(kind, names, expected)
    digest = Digest::SHA256.new
    Dir.glob("**/*.rs", base: folder).sort.each do |path|
      digest << path << "\0" << Digest::SHA256.file(File.join(folder, path)).digest
    end
    snapshot = SOURCES.fetch(kind).fetch(digest.hexdigest) do
      abort "#{kind}: Rust contents differ from all audited snapshots"
    end

    if kind == :upstream
      inventory(File.read(DOCUMENT)).each do |name, types|
        source = File.read(File.join(folder, "#{name}.rs"))
        declared = source.scan(/^pub (?:struct|enum|trait) (\w+)/).flatten
        check_names!("#{name}.rs public types", types, declared)
      end
    end
    puts "#{kind}: #{names.size} exports and Rust source contents verified (#{snapshot})"
  end

  def builder_signatures
    Dir[File.join(ROOT, "sig/**/*.rbs")].flat_map do |file|
      declarations = RBS::Parser.parse_signature(File.read(file)).last
      declarations.select { |decl| decl.name.to_s == "GPUI" }.flat_map do |gpui|
        gpui.members.grep(RBS::AST::Declarations::Class).select { |klass| klass.name.to_s == "Builder" }.flat_map do |klass|
          methods = klass.members.grep(RBS::AST::Members::MethodDefinition).filter_map do |member|
            member.name.to_s if member.kind == :instance
          end
          klass.members.grep(RBS::AST::Members::Alias).each do |entry|
            methods << entry.new_name.to_s if entry.instance? && methods.include?(entry.old_name.to_s)
          end
          methods
        end
      end
    end
  end

  def check_matrix!
    methods = GPUI::Builder.public_instance_methods(false).map(&:to_s)
    signatures = builder_signatures
    doc = File.read(DOCUMENT)
    types = inventory(doc)
    counts = Hash.new(0)
    rows = doc.lines.grep(/^\| `/)
    names = rows.map do |line|
      name, level, ruby, rust, tests, limit = line.split("|").drop(1).map(&:strip)
      name = name.delete("`")
      abort "Invalid exposure for #{name}" unless LEVELS.include?(level)
      counts[level] += 1
      abort "Missing boundary for #{name}" if limit.to_s.empty?
      if %w[internal missing].include?(level) && methods.include?(name)
        abort "#{name} now has a public builder; revisit its exposure"
      end
      api, markers, specs = [ruby, rust, tests].map { |field| field.scan(/`([^`]+)`/).flatten }
      unless level == "missing"
        abort "Incomplete evidence for #{name}" if [api, markers, specs].any?(&:empty?)
        api.each do |method|
          abort "#{name}: no public Builder##{method}" unless methods.include?(method)
          abort "#{name}: missing RBS for Builder##{method}" unless signatures.include?(method)
        end
        markers.each do |marker|
          path, _, code = marker.partition(":")
          abort "Bad native witness for #{name}" unless /\A\w+\.rs\z/.match?(path) && !code.empty?
          lines = File.readlines(File.join(ROOT, "ext/gpui/src", path))
          abort "#{name}: missing #{marker}" unless lines.any? { |s| !s.lstrip.start_with?("//") && s.include?(code) }
        end
        specs.each do |test|
          unless /\A\w+_test\.rb\z/.match?(test) && File.size?(File.join(ROOT, "test", test))
            abort "#{name}: invalid test evidence #{test}"
          end
        end
      end
      puts "#{name}: #{level} — #{api.empty? ? 'no builder' : api.join(', ')}"
      name
    end
    check_names!("docs/elements.md", names, MODULES)
    summary = LEVELS.map { |level| "#{counts[level]} #{level}" }.join(", ")
    abort "Outdated exposure summary: expected #{summary}" unless doc.include?(summary)
    puts "#{summary}; #{types.values.sum(&:length)} public type declarations inventoried"
    puts "Checked #{names.size} element modules against Ruby, RBS, Rust and test references"
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    cli = OptionParser.new do |opts|
      opts.banner = "Usage: ruby script/audit_elements.rb [--upstream DIR] [--crate DIR]"
      opts.on("--upstream DIR", "Audited upstream src/elements folder") { |dir| ElementAudit.check_source!(:upstream, dir) }
      opts.on("--crate DIR", "gpui-0.3.0 src/elements folder") { |dir| ElementAudit.check_source!(:crate, dir) }
    end
    cli.parse!
    abort cli.to_s unless ARGV.empty?
    ElementAudit.check_matrix!
  rescue OptionParser::ParseError, SystemCallError, RBS::ParsingError => e
    abort e.message
  end
end
