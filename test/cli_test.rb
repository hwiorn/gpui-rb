require "minitest/autorun"
require "open3"
require "tmpdir"
require "json"
require "pathname"
require "shellwords"
require "bundler"

class CliTest < Minitest::Test
  CLI = File.expand_path("../bin/gpui", __dir__)

  # allium:GPUI/CheckoutCLI
  def test_checkout_executable_scaffolds_and_inspects_using_its_own_library
    env = { "RUBYOPT" => nil, "RUBYLIB" => nil, "BUNDLE_GEMFILE" => nil, "BUNDLE_FROZEN" => nil,
            "PATH" => [File.dirname(RbConfig.ruby), ENV.fetch("PATH")].join(File::PATH_SEPARATOR) }
    command = Gem.win_platform? ? [RbConfig.ruby, CLI] : [CLI]
    out, err, status = Open3.capture3(env, *command, "new", "badge", "--template", "intake", chdir: @root)
    assert status.success?, "#{out}\n#{err}"
    badge = File.join(@root, "badge")
    assert_equal File.binread(File.expand_path("../examples/intake.rb", __dir__)), File.binread(File.join(badge, "app.rb"))

    # A different copy on the search path must not mask a broken checkout.
    FileUtils.mkdir_p(File.join(@root, "gpui"))
    File.write(File.join(@root, "gpui/cli.rb"), 'abort "wrong CLI loaded"')
    out, err, status = Open3.capture3(env.merge("RUBYLIB" => @root), *command, "inspect", chdir: badge)
    assert status.success?, err
    assert_equal "root", JSON.parse(out).fetch("kind")
    assert_includes out, "Visitor badge"
  end

  # allium:GPUI/DirectApp allium:GPUI/LocalDependency
  def test_checkout_launch_instructions_and_optional_bundler_use_the_generator
    checkout = File.join(@root, "source checkout")
    Dir.mkdir(checkout)
    FileUtils.cp_r(%w[bin lib gpui.gemspec].map { |path| File.expand_path("../#{path}", __dir__) }, checkout)
    env = { "RUBYOPT" => nil, "RUBYLIB" => nil, "BUNDLE_GEMFILE" => nil, "BUNDLE_FROZEN" => nil }
    out, err, status = Open3.capture3(env, RbConfig.ruby, "--disable-gems", "bin/gpui", "new", "example", chdir: checkout)
    assert status.success?, err
    assert_includes out, "ruby script/native.rb compile"
    assert_equal "bin/gpui run example/app.rb", out.lines.last.chomp
    refute_match(/bundle|steep|gem install/i, out)
    assert_includes File.read(File.join(checkout, "example/Gemfile")), 'gem "gpui", ">= 0.0.1.pre.1", path: ".."'
    assert_includes File.read(File.join(checkout, "example/Steepfile")), 'signature "../sig"'

    commands = invoke("new", "external")
    launcher, *args = Shellwords.split(commands.lines.last)
    assert_equal File.realpath(CLI), File.realpath(launcher, @root)
    assert_equal %w[run external/app.rb], args
    project = Pathname.new(@root).realpath.join("external")
    relative = Pathname.new(CLI).realpath.dirname.parent.relative_path_from(project)
    assert_includes project.join("Gemfile").read, "path: #{relative.to_s.dump}"
    assert_includes project.join("Steepfile").read, "signature #{relative.join("sig").to_s.dump}"
  end

  # allium:GPUI/LocalDependency allium:GPUI/LocalSignatures
  def test_checkout_app_can_optionally_bundle_offline_without_installing_gpui
    invoke("new", "badge", "--template", "intake")
    project = File.join(@root, "badge")
    env = ENV.keys.grep(/\A(?:BUNDLE_|BUNDLER_|RUBYOPT|RUBYLIB)/).to_h { |key| [key, nil] }
    env.merge!("GEM_HOME" => File.join(@root, "gems"), "GEM_PATH" => Gem.path.join(File::PATH_SEPARATOR),
               "BUNDLE_IGNORE_CONFIG" => "1", "BUNDLE_DISABLE_VERSION_CHECK" => "true")
    bundle = lambda do |*args|
      out, err, status = Open3.capture3(env, RbConfig.ruby, Gem.bin_path("bundler", "bundle"), *args, chdir: project)
      assert status.success?, "#{out}\n#{err}"
      out
    end
    bundle.call("install", "--local")
    actual = bundle.call("exec", "ruby", "-e", 'print File.realpath(Gem.loaded_specs.fetch("gpui").full_gem_path)')
    assert_equal File.realpath(File.join(__dir__, "..")), actual
    assert_includes bundle.call("exec", "gpui", "inspect"), "Visitor badge"
    assert_includes bundle.call("exec", "steep", "check", "-j", "1"), "No type error"
    assert_empty Dir[File.join(env.fetch("GEM_HOME"), "gems/gpui-*")]
  end

  # allium:GPUI/LocalNative
  def test_checkout_without_a_build_explains_how_to_build_the_library
    FileUtils.cp_r(File.expand_path("../lib", __dir__), @root)
    FileUtils.cp(File.expand_path("../gpui.gemspec", __dir__), @root)
    File.write(File.join(@root, "validate.rb"), <<~RUBY)
      require "gpui"
      GPUI.validate { |ui| ui.text("No window") }
    RUBY
    env = { "RUBYOPT" => nil, "RUBYLIB" => nil, "BUNDLE_GEMFILE" => nil, "BUNDLE_FROZEN" => nil }
    _, err, status = Open3.capture3(env, RbConfig.ruby, "-Ilib", "validate.rb", chdir: @root)
    refute status.success?
    assert_includes err, "ruby script/native.rb compile"
    refute_path_exists File.join(@root, "native")

    FileUtils.mkdir_p(File.join(@root, "other/gpui"))
    File.write(File.join(@root, "other/gpui/gpui_native.rb"), 'abort "unrelated native loader"')
    _, err, status = Open3.capture3(env, RbConfig.ruby, "-Ilib", "-Iother", "validate.rb", chdir: @root)
    refute status.success?
    assert_includes err, "ruby script/native.rb compile"
    refute_includes err, "unrelated native loader"
  end

  def test_commands_read_utf8_files_in_any_locale
    plain = { "LC_ALL" => "C", "LANG" => "C", "RUBYOPT" => nil }
    cli = File.expand_path("../bin/gpui", __dir__)
    [%w[examples], %w[example --inspect hello_world], %w[elements div]].each do |arguments|
      output, status = Bundler.with_unbundled_env { Open3.capture2e(plain, RbConfig.ruby, cli, *arguments) }
      assert status.success?, "#{arguments.join(' ')}: #{output.byteslice(0, 300)}"
    end
  end

  # allium:GPUI/QuickStart allium:GPUI/WorkbenchTemplates
  def test_template_catalog_and_self_contained_projects
    names = %w[hello counter calculator retro planner inventory market studio intake board booking]
    rows = invoke("templates").lines.map { |line| line.split(nil, 2) }
    assert_equal names, rows.map(&:first)
    assert rows.all? { |_, summary| !summary.to_s.strip.empty? }

    names.each do |name|
      invoke("new", name, "--template", name)
      source = File.binread(File.expand_path("../examples/#{name}.rb", __dir__))
      assert_equal source, File.binread(File.join(@root, name, "app.rb")), name
      assert_includes File.read(File.join(@root, name, "Steepfile")), 'signature "sig"'
      frame = JSON.parse(invoke("inspect", "#{name}/app.rb"))
      assert_equal "root", frame.fetch("kind")
      refute_empty frame.fetch("children")
    end
  end

  def test_template_is_not_a_path_and_never_replaces_an_existing_app
    %w[unknown ../hello hello.rb ../lib/gpui].each do |template|
      invoke("new", "unknown_template", "--template", template, success: false)
      refute_path_exists File.join(@root, "unknown_template")
    end
    invoke("new", "starter", "--template", "hello")
    path = File.join(@root, "starter", "app.rb")
    File.write(path, "my project")
    invoke("new", "starter", "--template", "calculator", success: false)
    assert_equal "my project", File.read(path)
  end

  def setup
    @root = Dir.mktmpdir
    @dir = @root
  end

  def teardown
    FileUtils.remove_entry_secure(@root)
  end

  def invoke(*args, success: true)
    out, err, status = Bundler.with_unbundled_env { Open3.capture3(RbConfig.ruby, CLI, *args, chdir: @dir) }
    assert_equal success, status.success?, "#{out}\n#{err}"
    out
  end

  def test_new_inspect_and_generate
    invoke("new", "my_app")
    invoke("new", "my_app", success: false)
    @dir = File.join(@root, "my_app")
    assert_includes File.read(File.join(@dir, "Steepfile")), 'signature "sig"'
    assert_equal "root", JSON.parse(invoke("inspect")).fetch("kind")
    invoke("generate", "component", "SideBar")
    assert File.file?(File.join(@dir, "components", "side_bar.rb"))
    File.write(File.join(@dir, "app.rb"), <<~APP)
      require "gpui"
      require_relative "components/side_bar"
      GPUI.run(theme: :dark) { |ui| ui.component(SideBar.new) }
    APP
    tree = JSON.parse(invoke("inspect"))
    assert_equal "SideBar", tree.dig("children", 0, "content")
    assert_equal 0x17191c, tree.dig("style", "background")
    invoke("generate", "component", "SideBar", success: false)
  end

  def test_run_forwards_exit_and_arguments
    File.write(File.join(@dir, "hello world.rb"), 'puts ARGV.fetch(0); exit 7 if ARGV.first == "bad"')
    assert_equal "hi\n", invoke("run", "hello world.rb", "hi")
    invoke("run", "hello world.rb", "bad", success: false)
  end

  def test_invalid_usage
    invoke("new", "../bad", success: false)
    invoke("generate", "component", "A/Bad", success: false)
    invoke("inspect", success: false)
    invoke("unknown", success: false)
  end

  def test_dev_restarts_after_change
    file = File.join(@dir, "app.rb")
    File.write(file, 'STDOUT.sync = true; puts "ready"; sleep 10')
    require "timeout"
    Bundler.with_unbundled_env do
      Open3.popen2e(RbConfig.ruby, CLI, "dev", chdir: @dir) do |_, stream, process|
        Timeout.timeout(8) do
          assert_equal "ready\n", stream.gets
          File.write(file, 'puts "reloaded"')
          assert_equal "reloaded\n", stream.gets
          assert process.value.success?
        end
      ensure
        Process.kill("TERM", process.pid) if process.alive?
      end
    end
  end
end
