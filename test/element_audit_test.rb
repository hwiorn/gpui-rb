# frozen_string_literal: true

require "minitest/autorun"
require "open3"
require "tmpdir"
require_relative "../script/audit_elements"

class ElementAuditTest < Minitest::Test
  SCRIPT = File.expand_path("../script/audit_elements.rb", __dir__)

  # allium:GPUI/ElementAudit
  def test_checkout_matrix_links_the_pinned_modules_to_the_binding
    out, err, status = Open3.capture3(RbConfig.ruby, SCRIPT)
    assert status.success?, err
    assert_includes out, "14 element modules"
    assert_includes out, "14 direct, 0 partial, 0 internal, 0 missing"
    assert_includes out, "56 public type declarations"
    assert_match(/^animation: direct .*\bwith_animation\b.*\bwith_animations\b.*\bwith_spring\b/, out)
    assert_match(/^interactivity: direct .*\bevent_scope\b.*\bcustom_element\b/, out)
    assert_match(/^text: direct .*\binteractive_text\b/, out)
    %w[container_query div image_cache list surface svg uniform_list].each do |name|
      assert_includes out, "#{name}: direct"
    end
    refute_includes out, "100%"
  end

  def test_subprimitives_cannot_disappear_from_the_inventory
    doc = File.read(File.expand_path("../docs/elements.md", __dir__))
    %w[InteractiveText SpringAnimationElement UniformListDecoration].each do |name|
      assert_includes doc, "`#{name}`"
      _, error = capture_io do
        assert_raises(SystemExit) { ElementAudit.inventory(doc.gsub("`#{name}`", "")) }
      end
      assert_includes error, "public type declarations"
    end
  end

  def test_upstream_module_drift_is_reported
    Dir.mktmpdir("elements") do |dir|
      File.write(File.join(dir, "mod.rs"), "mod invented;\npub use invented::*;\n")
      _, err, status = Open3.capture3(RbConfig.ruby, SCRIPT, "--upstream", dir)
      refute status.success?
      assert_includes err, "invented"
      assert_includes err, "uniform_list"
    end
  end
end
