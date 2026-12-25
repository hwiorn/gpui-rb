# frozen_string_literal: true

# Read only the two shipped guides. Never interpret a lookup as a filename,
# load an example, require Cargo or initialize the desktop.
module GPUI
  module ElementGuide
    module_function

    ROUTES = %w[Ruby Scoped Managed Hidden].freeze
    Entry = Data.define(:qualified_name, :route, :details)
    EXAMPLES = {
      "anchored" => "layers", "animation" => "motion", "canvas" => "layers", "container_query" => "layers",
      "deferred" => "layers", "div" => "layers", "image_cache" => "cache", "img" => "media",
      "interactivity" => "events", "list" => "list", "surface" => "media", "svg" => "media",
      "text" => "text", "uniform_list" => "uniform"
    }.freeze

    def read(path)
      text = File.read(path, encoding: "UTF-8")
      found = {}
      mod = nil
      text.each_line.with_index(1) do |line, index|
        location = "#{path}:#{index}"
        if line.start_with?("## ")
          mod = line[/^## \[`(\w+)`\]\(https:\/\/[^)]+\/\1\.rs(?:[?#][^)]*)?\)/, 1]
          raise ArgumentError, "#{location}: broken module link" if !mod && line.start_with?("## [`")
          next
        end
        next unless line.match?(/^\|\s*(?:free|`)/)

        owner, route, names, details = line.chomp.delete_prefix("|").delete_suffix("|").split("|", 4).map(&:strip)
        unless mod && ROUTES.include?(route) && owner.match?(/\A(?:free|`\w+`)\z/) &&
               names&.match?(/\A`\w+`(?:,\s*`\w+`)*\z/) && details && !details.empty?
          raise ArgumentError, "#{location}: malformed operation row"
        end
        links = details.scan(/\[RBS\]\(([^)]+)\)/).flatten
        if (route != "Hidden" && links.empty?) || !links.all? { |link|
          link.match?(%r{\A\.\./sig/[\w/-]+\.rbs\z}) && File.file?(File.expand_path(link, File.dirname(path)))
        }
          raise ArgumentError, "#{location}: missing RBS link"
        end
        names.scan(/`(\w+)`/).flatten.each do |name|
          key = [mod, (owner.delete("`") unless owner == "free"), name].compact.join("::")
          raise ArgumentError, "#{location}: duplicate #{key}" if found.key?(key)

          found[key] = Entry.new(key, route, details)
        end
      end
      counts = found.values.map(&:route).tally
      ROUTES.each do |route|
        declared = text.scan(/\*\*#{route} \((\d+)\)\*\*/).flatten.map(&:to_i)
        next if declared.empty? && !counts.key?(route)
        raise ArgumentError, "#{path}: #{route} count mismatch" unless declared == [counts.fetch(route, 0)]
      end
      found.values
    end

    def sample_for(entry, parts)
      return if entry.route == "Hidden"

      case entry.details
      when %r{sig/accessibility\.rbs} then "a11y"
      when %r{sig/image_store\.rbs} then "cache"
      when %r{sig/custom_element\.rbs} then "custom"
      when %r{sig/drag\.rbs} then "drag"
      when %r{sig/scroll_handle\.rbs} then "scroll"
      else
        return "tips" if parts.first == "interactivity" && parts.last.include?("tooltip")

        EXAMPLES.fetch(parts.first)
      end
    end

    def show(root, key = nil)
      upstream, extra = %w[element-methods element-crate].map { |name| read(File.join(root, "docs", "#{name}.md")) }
      if key.nil?
        puts "Native GPUI: #{upstream.length} upstream declarations, #{extra.length} crate-only (0.3.0)"
        upstream.group_by { |entry| entry.qualified_name.split("::").first }.each do |mod, entries|
          puts format("%-19s %3d   gpui example --inspect native/%s", mod, entries.length, EXAMPLES.fetch(mod))
        end
        puts "Find a native name: gpui elements ListState::scroll_to_end"
        return
      end

      matches = []
      { "upstream" => upstream, "0.3.0 crate-only" => extra }.each do |source, rows|
        rows.each do |entry|
          parts = entry.qualified_name.split("::")
          next unless parts.include?(key) || entry.qualified_name == key ||
                      (parts.size == 3 && parts.drop(1).join("::") == key)

          route = entry.route
          details = entry.details.gsub(/\[RBS\]\(\.\.\/(sig\/[^)]+)\)/, '\1')
          sample = sample_for(entry, parts)
          result = "#{entry.qualified_name} [#{route}, #{source}]\n  #{details}"
          result += "\n  gpui example --inspect native/#{sample}" if sample
          matches << result
        end
      end
      raise ArgumentError, "unknown element: #{key.inspect}; see gpui elements" if matches.empty?

      puts matches
    end
  end
end
