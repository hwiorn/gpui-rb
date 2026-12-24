# frozen_string_literal: true

require "open3"
require "fileutils"
require "tmpdir"
require "json"

abort "usage: ruby test/installed.rb INSTALL_DIR" unless ARGV.size == 1
install = File.realpath(ARGV.first)
spec = Gem::Specification.load(File.expand_path("../gpui.gemspec", __dir__))
installed = Dir[File.join(install, "specifications", "#{spec.full_name}*.gemspec")]
abort "expected one installed GPUI" unless installed.one?
package = Gem::Specification.load(installed.first)
expected = File.join(install, "gems", package.full_name)
if package.extensions.empty?
  spec.extensions = []
  spec.files = spec.files.reject { |f| f.start_with?("ext/") && !f.end_with?("LICENSE-APACHE") }
end
mismatches = spec.files.reject do |file|
  copy = File.join(expected, file)
  File.file?(copy) && File.binread(copy) == File.binread(file)
end
abort "Installed files differ: #{mismatches.join(', ')}" unless mismatches.empty?

env = { "PATH" => [File.join(install, "bin"), ENV.fetch("PATH")].join(File::PATH_SEPARATOR),
        "GEM_PATH" => ([install] + Gem.path).join(File::PATH_SEPARATOR),
        "BUNDLE_GEMFILE" => nil, "RUBYLIB" => nil, "RUBYOPT" => nil }
cli = File.join(install, "bin", "gpui")
system(env, RbConfig.ruby, File.join(__dir__, "ports_verify.rb"), "--installed", install, exception: true)
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    list, err, status = Open3.capture3(env, RbConfig.ruby, cli, "templates")
    abort err unless status.success?
    names = list.lines.map { |line| line.split.first }
    # allium:GPUI/DeskDelivery
    abort "wrong template catalog" unless names == %w[hello counter calculator retro planner inventory market studio intake board booking]
    names.each do |name|
      output, err, status = Open3.capture3(env, RbConfig.ruby, cli, "new", name, "--template", name)
      abort err unless status.success?
      abort "unexpected launch instructions" unless output.strip == "gpui run #{name}/app.rb"
      abort "checkout path leaked into installed app" if File.read(File.join(name, "Gemfile")).include?("path:")
      abort "missing installed signatures" unless File.read(File.join(name, "Steepfile")).include?('library "gpui"')
      source = File.join(name, "app.rb")
      abort "#{name} template differs" unless File.binread(source) == File.binread(File.join(expected, "examples", "#{name}.rb"))
      frame, err, status = Open3.capture3(env, RbConfig.ruby, cli, "inspect", source)
      abort err unless status.success?
      abort "missing #{name} layout" if JSON.parse(frame).fetch("children").empty?
    end
    system(env, RbConfig.ruby, File.join(__dir__, "templates.rb"), dir, exception: true)
    # Exercise the printed launch path without entering the native window loop.
    File.write("validate.rb", <<~'RUBY')
      require "gpui"
      GPUI.validate { |ui| ui.text("Installed launcher") }
      install = ARGV.fetch(0) + "/"
      ["gpui.rb", "gpui_native.#{RbConfig::CONFIG.fetch('DLEXT')}"].each do |file|
        loaded = $LOADED_FEATURES.select { |path| File.basename(path) == file }
        abort "wrong installed #{file}: #{loaded.inspect}" unless loaded.one? && File.realpath(loaded.first).start_with?(install)
      end
    RUBY
    system(env, RbConfig.ruby, cli, "run", "validate.rb", install, exception: true)
    system(env, RbConfig.ruby, cli, "new", "consumer", exception: true)
    Dir.chdir("consumer") do
      system(env, RbConfig.ruby, cli, "generate", "component", "Badge", exception: true)
      File.write("app.rb", <<~APP)
        require "gpui"
        require "gpui/gpui_native"
        require_relative "components/badge"
        GPUI.validate(size: [480, 320]) { |ui| ui.fade { |f| f.text("check") } }
        GPUI.run { |ui| ui.component(Badge.new) }
      APP
      out, err, status = Open3.capture3(env, RbConfig.ruby, cli, "inspect")
      abort err unless status.success?
      abort "generated component not rendered" unless JSON.parse(out).dig("children", 0, "content") == "Badge"
      system(env, RbConfig.ruby, cli, "package", "portable", "app.rb", "components/badge.rb", exception: true)
      packaged, err, status = Open3.capture3(env, RbConfig.ruby, cli, "inspect", "portable/src/app.rb")
      abort err unless status.success?
      abort "packaged app differs" unless JSON.parse(out) == JSON.parse(packaged)
      system(env, "bundle", "lock", "--local", exception: true)
      system(env, "bundle", "exec", "ruby", "-rgpui", "-e",
             'abort "incorrect gem path" unless Gem.loaded_specs.fetch("gpui").full_gem_path == ARGV.fetch(0)',
             expected, exception: true)
      names.each { |name| FileUtils.cp("../#{name}/app.rb", "components/#{name}.rb") }
      system(env, "bundle", "exec", "gpui", "check", exception: true)
      system(env, "bundle", "exec", "ruby", File.join(__dir__, "api_surface.rb"), exception: true)
      system(env.merge("GPUI_LSP_FOLDER" => "components"), "bundle", "exec", "ruby",
             File.join(__dir__, "diagnostics.rb"), exception: true)
      system(env.merge("GPUI_LSP_FOLDER" => "components"), "bundle", "exec", "ruby",
             File.join(__dir__, "completion.rb"), exception: true)
    end
  end
end
puts "Verified #{spec.files.length} files and installed consumer"
