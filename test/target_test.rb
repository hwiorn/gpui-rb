require "minitest/autorun"
require "open3"
require "json"
require "yaml"

class TargetTest < Minitest::Test
  # allium:GPUI/AppDelivery
  def test_excludes_machine_specific_goal_state
    rules = File.readlines(File.expand_path("../.gitignore", __dir__), chomp: true)
    assert_includes rules, "/.nexus/"
  end

  def test_native_event_suite_cannot_link_the_production_platform
    lock = File.read(File.join(__dir__, "platform", "Cargo.lock"))
    refute_match(/^name = "gpui_platform/, lock)
    runner = File.read(File.expand_path("../script/check.rb", __dir__))
    assert_includes runner, "test/platform/events.rb"
    assert_includes runner, "test/platform/keys.rb"
    assert_match(/"cargo", "test".+"--test", "editor"/, runner)
    assert_match(/"cargo", "test".+"--test", "highlights"/, runner)
    refute_includes runner, "test/lifecycle.rb"
  end

  # allium:GPUI/TypedFeatures
  def test_api_audit_is_in_source_and_installed_checks
    assert_includes File.read(File.expand_path("../script/check.rb", __dir__)), "test/api_surface.rb"
    assert_includes File.read(File.join(__dir__, "installed.rb")), "api_surface.rb"
  end

  def test_pull_requests_do_not_enter_the_native_packaging_workflow
    base = File.expand_path("../.github/workflows", __dir__)
    ci = YAML.safe_load_file(File.join(base, "ci.yml"))
    native = YAML.safe_load_file(File.join(base, "native.yml"))
    assert_includes ci.fetch("on"), "pull_request"
    refute_includes native.fetch("on"), "pull_request"
    assert_equal "./.github/workflows/ci.yml", native.dig("jobs", "checks", "uses")
    assert File.file?(File.expand_path("../script/check.rb", __dir__))
  end

  def test_linux_backends_enabled_on_platform_selector
    features = platform_features("linux")
    %w[wayland x11].each { |backend| assert_includes features, backend }
  end

  # allium:GPUI/MacText
  def test_macos_enables_the_platform_text_renderer
    assert_includes platform_features("macos"), "font-kit"
  end

  private

  def platform_features(os)
    manifest = File.expand_path("../ext/gpui/Cargo.toml", __dir__)
    out, err, status = Open3.capture3("cargo", "metadata", "--no-deps", "--format-version", "1", "--manifest-path", manifest)
    assert status.success?, err
    dependencies = JSON.parse(out).fetch("packages").first.fetch("dependencies")
    dependencies.select { |dep| dep["name"] == "gpui_platform" && dep["target"] == %(cfg(target_os = "#{os}")) }
                .flat_map { |dep| dep.fetch("features") }
  end
end
