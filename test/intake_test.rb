# frozen_string_literal: true

require "minitest/autorun"
require "gpui/testing"

class IntakeTest < Minitest::Test
  def test_invalid_email_segments_and_non_ascii_whitespace_do_not_confirm
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/intake.rb", __dir__))
    app.fill("Full name", "지민")
    ["user@example.\u3000", "a\u0000@x.io", "a@.test.io", "a@b..c", "a..b@x.io", "a@x.io."].each do |email|
      app.fill("Email", email).press("Create badge")
      refute app.text?("Badge ready"), email.inspect
      assert app.text?("Use an email like name@example.org")
    end
    app.fill("Email", "min.lee+guest@studio.example.org").press("Create badge")
    assert app.text?("Badge ready")
  ensure
    app&.close
  end

  # allium:GPUI/Intake allium:GPUI/TypedField
  def test_form_rejects_incomplete_labels_and_accepts_keyboard_submission
    app = GPUI::Testing::Driver.load(File.expand_path("../examples/intake.rb", __dir__))
    refute app.text?("Enter a name")
    app.press("Create badge")
    assert app.text?("Enter a name")
    assert app.text?("Use an email like name@example.org")
    app.fill("Full name", "한별").fill("Email", "a@")
    refute app.text?("Enter a name")
    assert app.text?("Use an email like name@example.org")
    app.fill("Email", "ruby@example.org").submit("Email")
    assert app.text?("Badge ready")
    assert app.text?("한별")
    app.press("Another badge")
    refute app.text?("한별")
    assert app.text?("Full name")
    refute app.text?("Enter a name")
  ensure
    app&.close
  end
end
