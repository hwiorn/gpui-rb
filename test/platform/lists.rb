# frozen_string_literal: true

require "gpui"
require "gpui_test_platform"
$LOAD_PATH.unshift(__dir__)
require_relative "gpui/gpui_native"
require "minitest/autorun"

class ListPlatformTest < Minitest::Test
  def drive(keys = nil, wheel: nil, &render)
    original = GPUI.method(:native_run)
    GPUI.define_singleton_method(:native_run) do |frames|
      if wheel && keys
        test_wheel_keys(frames, 82, 56, wheel, keys)
      elsif wheel
        test_wheel(frames, 82, 56, wheel)
      else
        test_keys(frames, keys || %w[tab])
      end
    end
    GPUI.run(&render)
  ensure
    GPUI.define_singleton_method(:native_run, original)
  end

  def test_uniform_lists_jump_to_distant_items_without_materializing_the_dataset
    reads = []
    drive do |ui|
      ui.uniform_list(count: 1_000_000, height: 96, row_height: 32, scroll_to: 9_000) do |item, index|
        reads << index
        item.text("Item #{index}")
      end
    end
    assert_includes reads, 9_000
    assert_operator reads.uniq.size, :<, 20
  end

  def test_bottom_alignment_uses_measured_item_heights
    reads = []
    drive do |ui|
      ui.list(count: 40, height: 140, alignment: :bottom) do |item, index|
        reads << index
        item.row(style: GPUI.style(height: 30 + index % 5 * 10)) { |row| row.text("Item #{index}") }
      end
    end
    assert_includes reads, 39
    assert_includes reads, 38
    assert_operator reads.uniq.size, :<, 15
  end

  def test_rendered_item_buttons_receive_keyboard_events_after_redraw
    picked = []
    drive(%w[tab enter]) do |ui|
      ui.uniform_list(count: 50, height: 120, row_height: 40) do |item, index|
        item.button("Open #{index}") { picked << index }
      end
    end
    assert_equal [0], picked
  end

  def test_wheel_scroll_advances_a_viewport_with_exactly_fitting_rows
    events = []
    reads = []
    drive(wheel: [-48, -48, -48]) do |ui|
      ui.list(count: 120, height: 128, on_scroll: ->(first, limit) { events << [first, limit] }) do |item, index|
        reads << index
        item.row(style: GPUI.style(height: 32)) { |row| row.text("Item #{index}") }
      end
    end
    refute_empty events
    assert events.all? { |first, limit| first >= 0 && first < limit && limit <= 120 }
    assert events.any? { |first, _| first.positive? }
    assert_operator reads.uniq.size, :<, 32
  end

  def test_list_buttons_retain_focus_across_session_frames
    %i[list uniform_list].each do |kind|
      hits = GPUI.state(0)
      drive(%w[tab enter enter]) do |ui|
        ui.public_send(kind, count: 1, height: 90, width: 165) do |row, _|
          row.button("Press") { hits.value += 1 }
        end
        ui.text("Count #{hits.value}")
      end
      assert_equal 2, hits.value, kind.to_s
    end
  end

  def test_focus_follows_the_same_list_when_a_sibling_is_inserted
    %i[list uniform_list container_query].each do |kind|
      hits = []
      expanded = GPUI.state(false)
      drive(%w[tab enter enter]) do |ui|
        viewport(ui, kind) { |row| row.button("Delete") { hits << :delete } } if expanded.value
        viewport(ui, kind) { |row| row.button("More") { expanded.value = true; hits << :more } }
      end
      assert_equal %i[more more], hits, kind.to_s
    end
  end

  def test_a_removed_list_does_not_focus_the_next_one
    %i[list uniform_list container_query].each do |kind|
      hits = []
      visible = GPUI.state(true)
      drive(%w[tab enter enter]) do |ui|
        viewport(ui, kind) { |row| row.button("More") { visible.value = false; hits << :more } } if visible.value
        viewport(ui, kind) { |row| row.button("Delete") { hits << :delete } }
      end
      assert_equal [:more], hits, kind.to_s
    end
  end

  def test_focus_follows_an_action_after_another_button_is_prepended
    %i[list uniform_list container_query].each do |kind|
      hits = []
      expanded = GPUI.state(false)
      drive(%w[tab enter enter]) do |ui|
        viewport(ui, kind) do |row|
          row.row do |line|
            line.button("Delete") { hits << :delete } if expanded.value
            line.button("More") { expanded.value = true; hits << :more }
          end
        end
      end
      assert_equal %i[more more], hits, kind.to_s
    end
  end

  def test_replacing_the_action_at_the_same_position_retires_focus
    %i[list uniform_list container_query].each do |kind|
      hits = []
      expanded = GPUI.state(false)
      drive(%w[tab enter enter]) do |ui|
        viewport(ui, kind) do |row|
          if expanded.value
            row.button("Delete") { hits << :delete }
          else
            row.button("More") { expanded.value = true; hits << :more }
          end
        end
      end
      assert_equal [:more], hits, kind.to_s
    end
  end

  def test_distinct_actions_with_identical_labels_are_not_interchangeable
    hits = []
    expanded = GPUI.state(false)
    drive(%w[tab enter enter]) do |ui|
      ui.list(count: 1, height: 90) do |row, _|
        if expanded.value
          row.button("Confirm") { hits << :delete }
        else
          row.button("Confirm") { expanded.value = true; hits << :expand }
        end
      end
    end
    assert_equal [:expand], hits
  end

  def test_keyed_items_keep_their_action_after_reordering
    %i[list uniform_list].each do |kind|
      hits = []
      names = GPUI.state(%w[North South])
      drive(%w[tab enter enter]) do |ui|
        rows = names.value
        ui.public_send(kind, count: 2, height: 90, item_key: ->(i) { rows.fetch(i) }) do |row, index|
          name = rows.fetch(index)
          row.button("Pick") { names.value = rows.reverse; hits << name }
        end
      end
      assert_equal %w[North North], hits, kind.to_s
    end
  end

  def test_replacing_a_keyed_record_with_an_identical_action_drops_focus
    %i[list uniform_list].each do |kind|
      hits = []
      name = GPUI.state("First")
      drive(%w[tab enter enter]) do |ui|
        record = name.value
        ui.public_send(kind, count: 1, height: 90, item_key: ->(_) { record }) do |row, _|
          row.row do |line|
            line.button("Open") { hits << record; name.value = "Next" }
            line.button(record) { hits << :caption }
          end
        end
      end
      assert_equal ["First"], hits, kind.to_s
    end
  end

  def test_keyed_viewports_and_buttons_distinguish_repeated_call_sites
    %i[list uniform_list container_query].each do |kind|
      hits = []
      flipped = GPUI.state(false)
      drive(%w[tab enter enter]) do |ui|
        order = flipped.value ? %i[b a] : %i[a b]
        order.each do |name|
          viewport(ui, kind, focus_key: name) do |row|
            row.row do |line|
              order.each do |action|
                line.button("Pick", focus_key: action) { flipped.value = true; hits << [name, action] }
              end
            end
          end
        end
      end
      assert_equal [[:a, :a], [:a, :a]], hits, kind.to_s
    end
  end

  def test_ordinary_buttons_do_not_handoff_focus_to_a_replacement
    hits = []
    expanded = GPUI.state(false)
    drive(%w[tab enter enter]) do |ui|
      if expanded.value
        ui.button("Delete") { hits << :delete }
      else
        ui.button("More") { expanded.value = true; hits << :more }
      end
    end
    assert_equal [:more], hits
  end

  def test_removing_an_indistinguishable_sibling_retires_the_group
    %i[regular list uniform_list container_query].each do |kind|
      hits = []
      visible = GPUI.state(%i[first second])
      drive(%w[tab enter enter]) do |ui|
        render = lambda do |box|
          box.row do |line|
            visible.value.each do |name|
              line.button("Open") { hits << name; visible.value = [:second] }
            end
          end
        end
        if kind == :regular
          render.call(ui)
        else
          viewport(ui, kind) { |row| render.call(row) }
        end
      end
      assert_equal [:first], hits, kind.to_s
    end
  end

  def test_removing_a_repeated_viewport_does_not_activate_its_sibling
    %i[list uniform_list container_query].each do |kind|
      hits = []
      visible = GPUI.state(%i[first second])
      drive(%w[tab enter enter]) do |ui|
        visible.value.each do |name|
          viewport(ui, kind) do |row|
            row.button("Open") { hits << name; visible.value = [:second] }
          end
        end
      end
      assert_equal [:first], hits, kind.to_s
    end
  end

  def test_unkeyed_list_rows_lose_focus_if_the_count_changes
    %i[list uniform_list].each do |kind|
      hits = []
      names = GPUI.state(%w[First Second])
      drive(%w[tab enter enter]) do |ui|
        rows = names.value
        ui.public_send(kind, count: rows.length, height: 90) do |row, index|
          row.button("Open") { hits << rows.fetch(index); names.value = rows.drop(1) }
        end
      end
      assert_equal ["First"], hits, kind.to_s
    end
  end

  def test_a_replaced_unkeyed_record_cannot_inherit_an_identical_action
    %i[list uniform_list].each do |kind|
      hits = []
      name = GPUI.state("First")
      drive(%w[tab enter enter]) do |ui|
        ui.public_send(kind, count: 1, height: 90) do |row, _|
          current = name.value
          row.row do |line|
            line.text(current)
            line.button("Open") { hits << current; name.value = "Next" }
          end
        end
      end
      assert_equal ["First"], hits, kind.to_s
    end
  end

  def test_ambiguous_reordering_after_activation_fails_closed
    %i[regular list uniform_list container_query].each do |kind|
      hits = []
      names = GPUI.state(%w[First Second])
      drive(%w[tab enter enter]) do |ui|
        names.value.each do |name|
          render = proc { |line| line.button("Open") { hits << name; names.value = names.value.reverse } }
          if kind == :regular
            render.call(ui)
          else
            viewport(ui, kind, &render)
          end
        end
      end
      assert_equal ["First"], hits, kind.to_s
    end
  end

  def test_reversing_indistinguishable_unkeyed_records_or_row_buttons_drops_focus
    %i[list uniform_list].product(%i[rows actions]).each do |kind, shape|
      hits = []
      names = GPUI.state(%w[First Second])
      drive(%w[tab enter enter]) do |ui|
        rows = names.value
        ui.public_send(kind, count: shape == :rows ? 2 : 1, height: 90) do |row, index|
          row.row do |line|
            (shape == :rows ? [rows.fetch(index)] : rows).each do |name|
              line.button("Open") { hits << name; names.value = rows.reverse }
            end
          end
        end
      end
      assert_equal ["First"], hits, "#{kind}, #{shape}"
    end
  end

  def test_distinct_labels_in_a_fixed_dataset_retain_focus
    %i[list uniform_list].each do |kind|
      hits = []
      drive(%w[tab enter enter]) do |ui|
        ui.public_send(kind, count: 2, height: 90) do |row, i|
          row.button("Open #{i}") { hits << i }
        end
      end
      assert_equal [0, 0], hits, kind.to_s
    end
  end

  def test_ordinary_button_key_can_track_an_intentionally_changing_label
    hits = GPUI.state(0)
    drive(%w[tab enter enter]) do |ui|
      ui.button("Count: #{hits.value}", focus_key: :counter) { hits.value += 1 }
    end
    assert_equal 2, hits.value
  end

  private def viewport(ui, kind, **options, &render)
    options[:count] = 1 unless kind == :container_query
    ui.public_send(kind, height: 90, width: 165, **options, &render)
  end

  def test_same_target_only_reapplies_on_an_explicit_revision_after_manual_scroll
    [[:uniform_list, 0, 1, -64], [:list, 39, 39, 64]].each do |kind, target, probe, delta|
      phase = GPUI.state(0)
      reads = [[], [], []]
      drive(%w[tab enter enter tab], wheel: [delta] * 6) do |ui|
        step = phase.value
        options = kind == :list ? { alignment: :bottom } : { row_height: 32 }
        ui.public_send(kind, count: 40, height: 128, scroll_to: target, scroll_revision: step / 2, **options) do |row, i|
          reads.fetch(step) << i
          row.row(style: GPUI.style(height: 32)) { |line| line.text("Row #{i}") }
        end
        ui.button("Refresh, then jump") { phase.value += 1 }
      end
      assert_equal 2, phase.value
      assert_includes reads[0], probe
      refute_empty reads[1]
      refute_includes reads[1], probe, "#{kind} should preserve manual scrolling on unrelated redraw"
      assert_includes reads[2], probe, "#{kind} should reapply the same explicit target"
    end
  end

  def test_scroll_failure_preserves_the_ruby_exception
    failure = RuntimeError.new("failed to report scroll range")
    error = assert_raises(RuntimeError) do
      drive(wheel: [-48]) do |ui|
        ui.list(count: 120, height: 128, on_scroll: ->(_, _) { raise failure }) do |item, index|
          item.text("Item #{index}")
        end
      end
    end
    assert_same failure, error
  end

  def test_lazy_render_failure_preserves_the_ruby_exception
    failure = RuntimeError.new("failed to load row")
    error = assert_raises(RuntimeError) do
      drive { |ui| ui.list(count: 2) { raise failure } }
    end
    assert_same failure, error
  end

  def test_native_validator_rejects_unsafe_list_requests
    session = GPUI::Session.new { |ui| ui.list(count: 12) { |item, _| item.text("row") } }
    frame = JSON.parse(session.snapshot)
    GPUI.send(:native_validate, JSON.generate(frame))
    bad_options = [
      { "height" => 0 }, { "width" => 0 }, { "scroll_to" => 12 }, { "count" => 100_001 },
      { "row_height" => 0 }, { "row_height" => 1, "height" => 513 },
      { "row_height" => 25, "alignment" => "bottom" }, { "row_height" => 20, "on_scroll" => true }
    ]
    bad_options.each do |fields|
      child = frame.fetch("children").first.merge(fields)
      invalid = frame.merge("children" => [child])
      assert_raises(ArgumentError) { GPUI.send(:native_validate, JSON.generate(invalid)) }
    end
  ensure
    session&.close
  end
end
