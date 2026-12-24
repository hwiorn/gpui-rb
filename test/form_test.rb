# frozen_string_literal: true

require "minitest/autorun"
require "gpui"

class FormTest < Minitest::Test
  def setup
    @form = GPUI::Form.new(name: "", email: "")
    @name = @form[:name].required
    @email = @form[:email].validate { |s| "Missing @" unless s.include?("@") }
  end

  def test_required_submission_and_hidden_errors
    assert_kind_of GPUI::State, @name
    refute @form.dirty?
    refute @form.valid?
    assert_nil @name.error
    assert_equal({ name: "Required", email: "Missing @" }, @form.errors)
    assert_predicate @form.errors, :frozen?
    refute @form.submit { flunk }
    assert_equal "Required", @name.error
    assert_equal "Missing @", @email.error
    @name.value = "  "
    assert_equal "Required", @name.error
    @name.value = "서울"
    assert_nil @name.error
    assert @form.dirty?
    @email.value = "a@b"
    assert @form.submit { |values|
      assert_predicate values, :frozen?
      assert_predicate values[:name], :frozen?
      assert_equal({ name: "서울", email: "a@b" }, values)
    }
    refute @form.dirty?
  end

  def test_cross_field_dependencies_are_reactive
    @email.validate { |v| "Mismatch" unless v == "#{@name.value}@example.com" }
    error = GPUI.computed { @email.error }
    @email.value = "A@example.com"
    assert_equal "Mismatch", error.value
    @name.value = "A"
    assert_nil error.value
    @form.reset
    assert_nil error.value
    refute @form.valid?
  end

  def test_callback_error_propagates_without_commit
    @form.load(name: "A", email: "a@b")
    @name.value = "B"
    failure = IOError.new("save")
    assert_same failure, assert_raises(IOError) { @form.submit { raise failure } }
    assert @form.dirty?
    @form.reset
    assert_equal "A", @name.value
    assert @form.submit { @name.value = "C" }
    assert @form.dirty?
    @form.reset
    assert_equal "A", @name.value
  end

  def test_load_is_atomic_and_keeps_bindings
    @name.value = "Edited"
    assert_raises(ArgumentError) { @form.load(name: "B") }
    assert_raises(ArgumentError) { @form.load(name: "B", email: "", extra: "") }
    assert_raises(TypeError) { @form.load(name: "B", email: 123) }
    assert_raises(ArgumentError) { @form.load(name: "B", email: "\xFF") }
    assert_equal "Edited", @name.value
    seen = []
    @name.subscribe { seen << [@form.values, @form.dirty?] }
    source = +"A"
    @form.load(name: source, email: "a@b")
    source.clear
    assert_equal [[{ name: "A", email: "a@b" }, false]], seen
    assert_same @name, @form[:name]
    @email.value = "invalid"
    @form.reset
    assert_nil @email.error
    assert_equal "a@b", @email.value
  end

  def test_bad_configuration
    assert_raises(ArgumentError) { GPUI::Form.new }
    assert_raises(ArgumentError) { GPUI::Form.new("name" => "") }
    assert_raises(TypeError) { GPUI::Form.new(name: nil) }
    assert_raises(KeyError) { @form[:other] }
    assert_raises(ArgumentError) { @form.submit }
    assert_raises(ArgumentError) { @name.required(" ") }
    assert_raises(ArgumentError) { @email.validate }
    assert_raises(TypeError) { @name.value = 1 }
    assert_nil @name.error
    field = GPUI::Field.new("a", required: true)
    field.validate { false }
    assert_raises(TypeError) { field.valid? }
    assert_raises(ArgumentError) { GPUI.build { |ui| ui.field(" ", field) } }
    assert_raises(TypeError) { GPUI.build { |ui| ui.field("X", GPUI.state("")) } }
  end

  def test_rejected_writes_do_not_touch_fields_or_commit
    assert_raises(RuntimeError) { GPUI.computed { @form.load(name: "B", email: "b@c") }.value }
    assert_raises(RuntimeError) { GPUI.computed { @name.value = "bad" }.value }
    assert_nil @name.error
    @form.load(name: "A", email: "a@b")
    @name.value = "B"
    prior = Thread.current.thread_variable_get(:gpui_worker)
    begin
      Thread.current.thread_variable_set(:gpui_worker, true)
      assert_raises(ThreadError) { @form.reset }
      assert_raises(ThreadError) { @form.submit { flunk } }
    ensure
      Thread.current.thread_variable_set(:gpui_worker, prior)
    end
    assert_equal "B", @name.value
    @form.reset
    assert_equal "A", @name.value
  end

  def test_session_edits_and_submits_using_existing_input
    field = GPUI::Field.new("", required: true)
    submissions = []
    session = GPUI::Session.new do |ui|
      ui.field("Name", field, hint: "Your name", placeholder: "Type here",
               on_submit: ->(text) { submissions << text })
    end
    nodes = JSON.parse(session.snapshot).dig("children", 0, "children")
    assert_equal "Your name", nodes.last.fetch("content")
    input = nodes.fetch(1)
    assert_equal "Type here", input.fetch("placeholder")
    id = input.fetch("id")
    error = session.edit(id, " ")
    assert_includes error, "Required"
    refute_includes error, "Your name"
    session.edit(id, "홍길동")
    session.submit(id)
    assert_equal ["홍길동"], submissions
  end
end
