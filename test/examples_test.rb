require "minitest/autorun"
require "open3"
require "json"

class ExamplesTest < Minitest::Test
  def test_runnable_examples_are_inspectable_without_native_windows
    root = File.expand_path("..", __dir__)
    examples = Dir[File.join(root, "examples", "*.rb")].map { |file| File.basename(file, ".rb") }.sort
    %w[calculator workspace desktop drag tasks windows menu forms chart adaptive explorer editor keyboard
       panes crosshair rich_text video highlights].each { |name| assert_includes examples, name }
    examples.each do |name|
      # Reject even attempts to load the event loop during an inspection.
      script = <<~'RUBY'
        require "gpui"
        module Kernel
          alias original_require require
          def require(path)
            abort "unexpected native extension" if path == "gpui/gpui_native"
            original_require(path)
          end
        end
        load "bin/gpui"
      RUBY
      out, err, status = Open3.capture3(RbConfig.ruby, "-Ilib", "-e", script, "inspect",
                                        "examples/#{name}.rb", chdir: root)
      assert status.success?, "#{name}: #{err}"
      payload = JSON.parse(out)
      frames = name == "windows" ? payload : [payload]
      assert_equal(name == "windows" ? 2 : 1, frames.size)
      frames.each { |frame| assert_equal "root", frame.fetch("kind") }
      if name == "desktop"
        assert_equal "org.example.gpui.notes", payload.dig("window", "identity", "identifier")
        assert_includes payload.fetch("children").map { |node| node["kind"] }, "file_drop"
      end
    end
  end
end
