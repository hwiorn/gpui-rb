# frozen_string_literal: true

require "rbconfig"
require_relative "checkout"

module GPUI
  class CLI
    TEMPLATES = {
      "hello" => "One small window, no state",
      "counter" => "Buttons and reactive state",
      "calculator" => "Four operations in a simple grid",
      "retro" => "Pocket calculator with keyboard input and history",
      "planner" => "Mobile-style task list and detail navigation",
      "inventory" => "Search, sort and edit a large virtual table",
      "market" => "Simulated quotes, charts and paper orders",
      "studio" => "Multi-document editor with find and replace",
      "intake" => "Small validated form and a badge preview",
      "board" => "Drag cards between lanes, undo edits and save a local project",
      "booking" => "Select a date and time for a local appointment"
    }.freeze
    private_constant :TEMPLATES

    NATIVE = {
      "native/a11y" => "Semantic controls, actions and virtual children",
      "native/cache" => "Inspect and evict retained images",
      "native/custom" => "Define native layout, prepaint and paint callbacks",
      "native/drag" => "Accept or reject drops with target feedback",
      "native/events" => "Trace capture, bubbling and action bindings",
      "native/layers" => "Measure canvas bounds and control child paint order",
      "native/list" => "Measure and edit a variable-height list",
      "native/media" => "Fit images and NV12 surfaces; animate SVG transforms",
      "native/motion" => "Sequence styles with easing, steps and springs",
      "native/scroll" => "Move a viewport and observe native bounds",
      "native/text" => "Measure text and test positions on wrapped lines",
      "native/tips" => "Show styled and hoverable tooltips",
      "native/uniform" => "Decorate, flip and scroll fixed-height rows"
    }.freeze
    private_constant :NATIVE

    USAGE = <<~TEXT
      gpui templates
      gpui elements [MODULE | OWNER | NAME | OWNER::NAME]
      gpui examples [native]
      gpui example [--inspect | --path] NAME [arguments...]
      gpui new NAME [--template TEMPLATE]
      gpui generate component ClassName
      gpui run [app.rb] [arguments...]
      gpui package NAME ENTRY.rb [ASSET ...] [--runtime DIR]
      gpui inspect [app.rb]
      gpui dev [--preserve]
      gpui check
    TEXT

    def call(args)
      case args
      in ["elements"] | ["elements", String]
        require_relative "element_guide"
        ElementGuide.show(Checkout::ROOT, args[1])
      in ["examples"] | ["examples", "native"]
        (args[1] ? NATIVE : examples).each { |name, summary| puts format("%-40s%s", name, summary) }
      in ["example", "--inspect", String => name, *rest]
        inspect_app(example_path(name), rest)
      in ["example", "--path", String => name]
        puts example_path(name)
      in ["example", String => name, *rest]
        call(["run", example_path(name), *rest])
      in ["templates"]
        TEMPLATES.each { |id, summary| puts format("%-12s%s", id, summary) }
      in ["new", /\A[a-zA-Z][a-zA-Z_0-9-]*\z/ => name, "--template", String => template]
        raise ArgumentError, "unknown template; see gpui templates" unless TEMPLATES.key?(template)

        scaffold(name, File.binread(File.expand_path("../../examples/#{template}.rb", __dir__)))
      in ["new", /\A[a-zA-Z][a-zA-Z_0-9-]*\z/ => name]
        scaffold(name)
      in ["generate", "component", /\A[A-Z][a-zA-Z0-9]*\z/ => name]
        component(name)
      in ["run", *rest]
        exec(RbConfig.ruby, "-I", File.expand_path("..", __dir__), "--",
             File.expand_path(rest.shift || "app.rb"), *rest)
      in ["package", /\A[a-zA-Z][a-zA-Z_0-9-]*\z/ => name, entry, *assets]
        package(name, entry, assets)
      in ["dev"] | ["dev", "--preserve"]
        develop(args.length == 2)
      in ["check"]
        exec("steep", "check")
      in ["inspect"] | ["inspect", String]
        inspect_app(args[1] || "app.rb")
      in [] | ["-h"] | ["--help"]
        puts USAGE
      else
        abort USAGE
      end
    rescue SystemCallError, LoadError, ArgumentError => error
      abort "gpui: #{error.message}"
    end

    private

    def examples
      require "json"
      catalog = JSON.parse(File.read(File.join(Checkout::ROOT, "examples", "catalog.json"), encoding: "UTF-8"))
      { "official" => "gpui", "community" => "awesome_gpui" }.each_with_object({}) do |(group, folder), index|
        catalog.fetch(group).each do |entry|
          index["#{folder}/#{entry.fetch('name')}"] = entry.fetch("summary")
        end
      end.merge(NATIVE)
    rescue JSON::ParserError, KeyError, TypeError => error
      raise ArgumentError, "invalid example catalog: #{error.message}"
    end

    def example_path(name)
      id = name.include?("/") ? name : "gpui/#{name}"
      unless id.match?(%r{\A(?:gpui|awesome_gpui|native)/[a-z0-9_]+\z}) && examples.key?(id)
        raise ArgumentError, "unknown example: #{name}; see gpui examples"
      end

      relative = NATIVE.key?(id) ? id.tr("/", "_") : id
      path = File.join(Checkout::ROOT, "examples", "#{relative}.rb")
      raise ArgumentError, "missing packaged example: #{id}" unless File.file?(path)

      path
    end

    def package(name, entry, assets)
      require "fileutils"
      require "json"
      raise ArgumentError, "entry must be a Ruby file" unless entry.end_with?(".rb")

      if assets[-2] == "--runtime"
        _, runtime = assets.pop(2)
        runtime_files = runtime_manifest(runtime)
      end
      files = [entry, *assets].sort
      raise ArgumentError, "duplicate package path" unless files.uniq(&:downcase).size == files.size

      files.each { |file| validate_source(file) }
      manifest = { entry:, files:, runtime: { ruby: ">= 3.2", gpui: ">= 0.0.1.pre.1" } }
      manifest[:runtime][:files] = runtime_files if runtime
      Dir.mkdir(name)
      begin
        files.each do |file|
          target = File.join(name, "src", file)
          FileUtils.mkdir_p(File.dirname(target))
          File.open(target, "wbx") { |out| IO.copy_stream(file, out) }
        end
        File.write("#{name}/manifest.json", JSON.pretty_generate(manifest) + "\n", mode: "wx")
        if runtime
          bundle_runtime(name, runtime, runtime_files, entry)
        else
          File.write("#{name}/run.rb", <<~LAUNCH, mode: "wx")
            require "rbconfig"
            Dir.chdir(File.join(__dir__, "src"))
            exec(RbConfig.ruby, "--", #{entry.dump}, *ARGV)
          LAUNCH
        end
        complete = true
      ensure
        FileUtils.remove_entry_secure(name) unless complete
      end
      puts(runtime ? "./#{name}/run" : "ruby #{name}/run.rb")
    end

    def runtime_manifest(dir)
      path = "#{dir}/runtime.json"
      validate_source(path)
      data = JSON.parse(File.read(path, encoding: "UTF-8"))
      files = data["files"] if data.is_a?(Hash)
      unless files.is_a?(Array) && files.all?(String) && files.uniq(&:downcase).size == files.size
        raise ArgumentError, "expected unique runtime files"
      end
      unless files.include?("bin/ruby") && files.include?("gems/lib/gpui.rb") &&
          files.any? { |file| %w[gems/lib/gpui/gpui_native.bundle gems/lib/gpui/gpui_native.so].include?(file) }
        raise ArgumentError, "runtime requires bin/ruby, gpui.rb and native gpui"
      end
      files.each do |file|
        unless file == "bin/ruby" || file.start_with?("lib/", "gems/lib/", "licenses/")
          raise ArgumentError, "unexpected runtime file: #{file}"
        end
        validate_source("#{dir}/#{file}")
      end
      raise ArgumentError, "bin/ruby is not executable" unless File.executable?("#{dir}/bin/ruby")

      files.sort
    rescue JSON::ParserError
      raise ArgumentError, "invalid runtime.json"
    end

    def bundle_runtime(name, runtime, files, entry)
      files.each do |file|
        target = "#{name}/runtime/#{file}"
        FileUtils.mkdir_p(File.dirname(target))
        File.open(target, "wbx") { |out| IO.copy_stream("#{runtime}/#{file}", out) }
      end
      File.chmod(0o755, "#{name}/runtime/bin/ruby")
      File.write("#{name}/run", <<~'SH', mode: "wx")
        #!/bin/sh
        set -eu
        unset CDPATH RUBYOPT RUBYLIB RUBYPATH GEM_HOME GEM_PATH BUNDLE_GEMFILE RUBYGEMS_GEMDEPS
        cd -P -- "${0%/*}"
        exec ./runtime/bin/ruby --disable-gems --disable-rubyopt ./run.rb "$@"
      SH
      File.chmod(0o755, "#{name}/run")
      File.write("#{name}/run.rb", <<~LAUNCH, mode: "wx")
        root = File.join(__dir__, "runtime")
        $LOAD_PATH.replace([File.join(root, "gems/lib"), File.join(root, "lib")] +
          $LOAD_PATH.select { |path| path.start_with?(root + "/") })
        Dir.chdir(File.join(__dir__, "src"))
        $PROGRAM_NAME = File.expand_path(#{entry.dump})
        load $PROGRAM_NAME
      LAUNCH
    end

    def validate_source(file)
      parts = file.split("/", -1)
      unless parts.all? { |part| /\A[[:alnum:]_][[:alnum:]_. -]*\z/.match?(part) && !part.end_with?(".", " ") }
        raise ArgumentError, "invalid package path: #{file}"
      end
      path = "."
      parts.each do |part|
        path = File.join(path, part)
        raise ArgumentError, "symlink in package path: #{file}" if File.symlink?(path)
      end
      raise ArgumentError, "not a regular file: #{file}" unless File.file?(file)
    end

    def revisions
      Dir["app.rb", "components/**/*.rb"].to_h { |file| [file, File.mtime(file)] }
    end

    def develop(preserve)
      require_relative "reload" if preserve
      saved = {}
      loop do
        initial = revisions
        command = [RbConfig.ruby, "-I", File.expand_path("..", __dir__)]
        parent = child = reader = pid = nil
        begin
          if preserve
            parent, child = UNIXSocket.pair
            pid = Process.spawn(*command, "-rgpui/reload_boot", "app.rb", 3 => child)
            child.close
            parent.write(JSON.generate(saved) + "\n")
            reader = Thread.new do
              while (message = Reload.read(parent))
                saved = message
              end
            end
          else
            pid = Process.spawn(*command, "app.rb")
          end
          while revisions == initial
            if (result = Process.wait2(pid, Process::WNOHANG))
              pid = nil
              exit(result.last.exitstatus || 128 + result.last.termsig)
            end
            sleep 0.25
          end
        ensure
          stop(pid) if pid
          child&.close
          parent&.close_read if reader && !reader.join(0.5)
          parent&.close
          reader&.value
        end
      end
    end

    def stop(pid)
      return if Process.wait(pid, Process::WNOHANG)

      Process.kill("TERM", pid)
      20.times do
        return if Process.wait(pid, Process::WNOHANG)
        sleep 0.05
      end
      Process.kill("KILL", pid)
      Process.wait(pid)
    end

    def scaffold(name, source = nil)
      require "fileutils"
      launcher = "gpui"
      signatures = 'library "gpui"'
      if Checkout.source?
        require "pathname"
        require "shellwords"
        root = Pathname.new(Checkout::ROOT).realpath
        cwd = Pathname.pwd.realpath
        checkout = root.relative_path_from(cwd)
        relative = root.relative_path_from(cwd.join(name))
        dependency = ", path: #{relative.to_s.dump}"
        # RubyGems can ignore path gems with uninstalled native extensions during RBS lookup.
        signatures = "signature #{relative.join("sig").to_s.dump}"
        launcher = Shellwords.escape(checkout.join("bin/gpui").to_s)
      end
      Dir.mkdir(name)
      begin
        Dir.mkdir("#{name}/sig")
        Dir.mkdir("#{name}/components")
        File.write("#{name}/Gemfile", <<~GEMS, mode: "wx")
          source "https://rubygems.org"
          gem "gpui", ">= 0.0.1.pre.1"#{dependency}
          gem "steep", "~> 1.10", group: :development
        GEMS
        File.write("#{name}/Steepfile", <<~CONFIG, mode: "wx")
          target :app do
            #{signatures}
            signature "sig"
            check "app.rb"
            check "components"
          end
        CONFIG
        source ||= <<~APP
          require "gpui"

          count = GPUI.state(0)
          GPUI.run(title: "#{name}") do |ui|
            ui.column(gap: 8) do |col|
              col.text("Count: \#{count.value}")
              col.button("+") { count.value += 1 }
            end
          end
        APP
        File.write("#{name}/app.rb", source, mode: "wbx")
        complete = true
      ensure
        FileUtils.remove_entry_secure(name) unless complete
      end
      if checkout && !Checkout.native_extension
        puts "Build GPUI once in #{root}: ruby script/native.rb compile"
      end
      puts "#{launcher} run #{name}/app.rb"
    end

    def component(name)
      file = name.gsub(/([a-z0-9])([A-Z])/, '\1_\2').downcase
      source = "components/#{file}.rb"
      signature = "sig/#{file}.rbs"
      raise ArgumentError, "component exists" if File.exist?(source) || File.exist?(signature)
      raise ArgumentError, "run inside a gpui project" unless %w[components sig].all? { |dir| File.directory?(dir) && !File.symlink?(dir) }

      File.write(source, <<~RUBY, mode: "wx")
        class #{name} < GPUI::Component
          def render(ui)
            ui.text("#{name}")
          end
        end
      RUBY
      File.write(signature, <<~RBS, mode: "wx")
        class #{name} < GPUI::Component
          def render: (GPUI::Builder ui) -> void
        end
      RBS
      puts "#{source}\n#{signature}"
    end

    def inspect_app(path, arguments = [])
      require "gpui"
      ARGV.replace(arguments)
      snapshot = nil
      GPUI.define_singleton_method(:windows) do |**options, &block|
        raise ArgumentError, "expected one GPUI.run" if snapshot
        raise ArgumentError, "missing UI block" unless block

        app = GPUI::Windows.new(**options)
        block.call(app)
        frames = app.frames
        snapshot = frames.one? ? frames.first : "[" + frames.join(",") + "]"
      end
      load File.expand_path(path)
      abort "gpui: no GPUI.run found" unless snapshot
      puts snapshot
    end
  end
end
