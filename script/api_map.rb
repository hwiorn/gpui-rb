# frozen_string_literal: true

# Every public GPUI item has a decision in docs/api-map.md.
#
#   ruby script/api_map.rb                      check the stored item list
#   ruby script/api_map.rb --rustdoc gpui.json  also compare the list with rustdoc JSON
#   ruby script/api_map.rb --update [--rustdoc gpui.json]
#                                               store a new item list and the items now in use
#
# The item list comes from rustdoc on macOS. script/api_map/linux.txt adds, by hand, the
# items GPUI compiles for Linux only.
module ApiMap
  ROOT = File.expand_path("..", __dir__)
  ITEMS = File.join(ROOT, "script/api_map/items.txt")
  LINUX = File.join(ROOT, "script/api_map/linux.txt")
  USED = File.join(ROOT, "script/api_map/used.txt")
  GUIDE = File.join(ROOT, "docs/api-map.md")
  ROUTES = %w[Ruby Shorthand Rust Mobile Omitted].freeze
  # Size presets repeat a value Style takes as a number: m_4, max_w_1_2, rounded_tl_lg.
  PRESET = /\A(?:m[xytblr]?|p[xytblr]?|w|h|size|(?:min|max)_(?:w|h|size)|gap(?:_[xy])?|top|bottom|left|right|inset|
             rounded(?:_\w+)?|border(?:_[xytblr])?|shadow|text|flex_(?:grow|shrink|basis)|basis|line_clamp|scrollbar_width|
             text_decoration)_(?:neg_)?(?:\d+(?:_\d+|p\d+)?|px|full|auto|none|\d?x[sl]|\dxs|sm|md|lg|base)\z/x
  Decision = Data.define(:owner, :names, :route, :line)

  # Which GPUI items the bridge source mentions in a form that can use them. Types are not
  # resolved, so a method of the same name on another type still counts.
  class Usage
    NOISE = %r{'(?:\\.|[^'\\])'|"(?:\\.|[^"\\])*"|//[^\n]*|/\*.*?\*/}m
    DEFINITION = /\b(?:fn|mod|let(?: mut)?|struct|enum|const|static|type)\s+(\w+)/

    def initialize(source)
      code = source.gsub(NOISE, " ")
      @traits = set(code.scan(/\bimpl\b[^{;]*?\b(\w+)(?:<[^{;]*?>)?\s+for\b/).flatten)
      @defined = set(code.scan(DEFINITION).flatten)
      code = code.gsub(DEFINITION, " ")
      @words = set(code.scan(/\w+/))
      body = code.gsub(/^\s*(?:pub(?:\([^)]*\))?\s+)?use\s[^;]*;/, " ")
      # A call, or a function named through its type, as in map(App::beep).
      @calls = set(body.scan(/(?:\.|::)\s*(\w+)\s*(?:\(|::<)|\b[A-Z]\w*(?:::<[^;(]*?>)?::\s*(\w+)/).flatten.compact)
      @fields = set(body.scan(/\b(\w+)\s*:(?!:)|(?<!\.)\.\s*(\w+)|[{,]\s*(\w+)\s*(?=[,}])/).flatten.compact)
      @paths = set(code.scan(/\b(\w+)::(\w+)/))
      code.scan(/\b(\w+)::\{([^{}]*)\}/) { |owner, names| names.scan(/\w+/) { |name| @paths[[owner, name]] = true } }
      # "impl From<Cursor> for CursorStyle" names the variants of CursorStyle as Self.
      code.split(/^(?=impl\b)/).each do |block|
        owner = block[/\Aimpl\b[^{]*?\bfor\s+(?:\w+::)*(\w+)/, 1]
        block.scan(/\bSelf::(\w+)/) { |(name)| @paths[[owner, name]] = true } if owner
      end
      # "use gpui::Fill as GpuiFill" or "gpui::ObjectFit as Native".
      code.scan(/\b(\w+)\s+as\s+(\w+)/).each do |real, other|
        @paths.keys.each { |owner, name| @paths[[real, name]] = true if owner == other }
      end
    end

    def uses?(owner, kind, name)
      case kind
      when "function", "assoc_const" then @calls.key?(name)
      when "trait item" then @calls.key?(name) || (@traits.key?(owner) && @defined.key?(name))
      when "variant" then @paths.key?([owner, name])
      when "field" then @fields.key?(name)
      else @words.key?(name)
      end
    end

    private

    def set(values) = values.to_h { |value| [value, true] }
  end

  module_function

  # Lines of "Owner | kind | name name ...".
  def parse(text)
    text.lines(chomp: true).reject { |line| line.empty? || line.start_with?("#") }.flat_map do |line|
      owner, kind, names = line.split(" | ", 3)
      raise ArgumentError, "invalid item line: #{line}" unless names

      names.split.map { |name| [owner, kind, name] }
    end
  end

  def bridge_usage(root = ROOT)
    Usage.new(Dir[File.join(root, "ext/gpui/src/**/*.rs")].sort.map { |path| File.read(path) }.join("\n"))
  end

  # New items that a "*" row decides before anybody has looked at them.
  def unseen(known, fresh, decisions)
    owners = decisions.select { |decision| decision.names.nil? }.map(&:owner)
    (fresh - known).select { |owner, _, _| owners.include?(owner) }.map { |owner, _, name| "#{owner}::#{name}" }
  end

  # Table rows of "| `Owner` | names or * | Route | Ruby counterpart or reason |".
  def decisions(text)
    text.lines(chomp: true).each_with_index.filter_map do |line, index|
      next unless line.start_with?("| `")

      owner, names, route, reason = line.split("|").drop(1).map(&:strip)
      unless ROUTES.include?(route) && reason && !reason.empty?
        raise ArgumentError, "docs/api-map.md:#{index + 1}: expected a route of #{ROUTES.join(", ")} and a reason"
      end
      Decision.new(owner.delete("`"), names == "*" ? nil : names.scan(/`([^`]+)`/).flatten, route, index + 1)
    end
  end

  # Return the problems a reader has to solve.
  def problems(items, used, usage, decisions)
    exact = {}
    owners = {}
    decisions.each do |decision|
      (decision.names || [nil]).each do |name|
        table, key = name ? [exact, [decision.owner, name]] : [owners, decision.owner]
        return ["docs/api-map.md:#{decision.line}: #{key.inspect} is decided twice"] if table.key?(key)

        table[key] = decision
      end
    end
    matched = {}
    kinds = {}
    open = items.filter_map do |owner, kind, name|
      (kinds["#{owner}::#{name}"] ||= []) << [owner, kind, name]
      row = exact[[owner, name]]
      matched[[owner, name]] = true if row
      matched[owner] = true if owners[owner]
      next if row || owners[owner] || usage.uses?(owner, kind, name) || PRESET.match?(name)

      "#{owner}::#{name} has no decision in docs/api-map.md"
    end
    stale = exact.keys.reject { |key| matched[key] }.map { |owner, name| "#{owner}::#{name} is decided but GPUI does not have it" }
    stale.concat(owners.keys.reject { |owner| matched[owner] }.map { |owner| "#{owner} is decided but GPUI does not have it" })
    lost = used.select { |item| kinds.key?(item) && kinds[item].none? { |owner, kind, name| exact[[owner, name]] || usage.uses?(owner, kind, name) } }
               .map { |item| "#{item} was used by the bridge and is gone; restore it, or give it a row of its own in docs/api-map.md" }
    open + stale + lost
  end

  # Ruby names in the guide must exist, so a renamed method cannot leave a stale map.
  def missing_ruby(text)
    lib = File.join(ROOT, "lib")
    $LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
    require "gpui/testing"
    text.scan(/`(GPUI(?:::\w+)*)([#.])(\w+[?!=]?)`/).uniq.filter_map do |path, mark, name|
      target = Object.const_get(path)
      found = mark == "#" ? target.method_defined?(name) : target.respond_to?(name)
      "#{path}#{mark}#{name} in docs/api-map.md does not exist" unless found
    rescue NameError
      "#{path} in docs/api-map.md does not exist"
    end
  end

  # Walk rustdoc JSON from the crate root through public modules and re-exports.
  class Rustdoc
    def initialize(document)
      @index = document.fetch("index")
      @items = Hash.new { |hash, key| hash[key] = {} }
      @seen = {}
      visit(@index.fetch(document.fetch("root").to_s))
    end

    def to_s
      @items.sort.map { |(owner, kind), names| "#{owner} | #{kind} | #{names.keys.sort.join(" ")}" }.join("\n") + "\n"
    end

    private

    def add(owner, kind, name)
      @items[[owner, kind]][name] = true if name
    end

    def each(ids)
      ids.each { |id| (item = @index[id.to_s]) && yield(item) }
    end

    def visit(item, name = item["name"])
      kind, body = item.fetch("inner").first
      return visit_use(body) if kind == "use"
      return if @seen[item["id"]]

      @seen[item["id"]] = true
      case kind
      when "module" then each(body["items"]) { |child| visit(child) if child["visibility"] == "public" }
      when "struct"
        add("(types)", kind, name)
        methods(name, body["impls"])
        fields = body["kind"].is_a?(Hash) ? body["kind"].dig("plain", "fields") : nil
        each(fields || []) { |field| add(name, "field", field["name"]) if field["visibility"] == "public" }
      when "enum"
        add("(types)", kind, name)
        each(body["variants"]) { |variant| add(name, "variant", variant["name"]) }
        methods(name, body["impls"])
      when "trait"
        add("(types)", kind, name)
        each(body["items"]) { |member| add(name, "trait item", member["name"]) }
      else add("(free)", kind, name)
      end
    end

    def visit_use(body)
      target = body["id"] && @index[body["id"].to_s]
      if target
        visit(target, body["is_glob"] ? target["name"] : body["name"])
      elsif !body["is_glob"]
        add("(re-exported)", "use", body["source"])
      end
    end

    def methods(name, impls)
      each(impls) do |item|
        impl = item.dig("inner", "impl")
        next if impl["trait"] || impl["is_synthetic"] || impl["blanket_impl"]

        each(impl["items"]) { |method| add(name, method["inner"].keys.first, method["name"]) if method["visibility"] == "public" }
      end
    end
  end

  def run(argv)
    update = argv.delete("--update")
    flag, path = argv
    raise ArgumentError, "usage: api_map.rb [--update] [--rustdoc FILE]" unless argv.empty? || (flag == "--rustdoc" && path && argv.length == 2)

    locked = File.read(File.join(ROOT, "ext/gpui/Cargo.lock"))[/name = "gpui"\nversion = "([^"]+)"/, 1]
    header = "# Public items of gpui #{locked}, from rustdoc JSON. Regenerate with script/api_map.rb --update.\n"
    guide = File.read(GUIDE)
    decided = decisions(guide)
    text = File.read(ITEMS)
    if path
      require "json"
      fresh = header + Rustdoc.new(JSON.parse(File.read(path), max_nesting: false)).to_s
      if update
        unseen(parse(text), parse(fresh), decided).each { |item| puts "New and decided by a * row, please read: #{item}" }
        text = fresh
      end
      abort "script/api_map/items.txt differs from #{path}" unless text == fresh
    end
    linux = File.read(LINUX)
    abort "script/api_map/items.txt does not describe gpui #{locked}" unless text.start_with?(header)
    abort "script/api_map/linux.txt does not describe gpui #{locked}" unless linux.start_with?("# Items gpui #{locked} compiles for Linux only")
    items = parse(text) + parse(linux)
    usage = bridge_usage
    found = problems(items, File.readlines(USED, chomp: true), usage, decided) + missing_ruby(guide)
    abort "#{found.first(80).join("\n")}\n#{found.length} problems" unless found.empty?
    # Only now, so that an update cannot hide a loss or an unread item.
    File.write(ITEMS, text) if update
    in_use = items.select { |item| usage.uses?(*item) }.map { |owner, _, name| "#{owner}::#{name}" }.uniq.sort
    File.write(USED, in_use.join("\n") + "\n") if update
    puts "Checked #{items.length} public GPUI items: #{in_use.length} in use, the rest decided"
  end
end

ApiMap.run(ARGV) if $PROGRAM_NAME == __FILE__
