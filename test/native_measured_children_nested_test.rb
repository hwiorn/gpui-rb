# frozen_string_literal: true
# allium:GPUI/ScopeComposition allium:GPUI/ScopeRows allium:GPUI/ScopeUniform
require "minitest/autorun"
require "gpui"

class NativeMeasuredChildrenNestedTest < Minitest::Test
  KINDS = %i[container_query list uniform_list].freeze

  def teardown
    @app&.close
  end

  def viewport(builder, kind, &block)
    options = kind == :container_query ? {} : { count: 4000 }
    builder.public_send(kind, width: 180, height: 80, **options, &block)
  end

  def root
    JSON.parse(@app.snapshot).fetch("children").first
  end

  def read(node, index = 0)
    id, gen = node.values_at("id", "generation")
    if node.fetch("kind") == "container_query"
      payload = @app.container_content(id, gen, 120 + index, 60)
      JSON.parse(payload) if payload
    else
      JSON.parse(@app.list_items(id, gen, index, index + 1)).first
    end
  end

  def test_all_viewport_pairs_preserve_route_and_focused_control
    KINDS.product(KINDS).each do |outer, inner|
      calls = []
      @app = GPUI::Session.new do |ui|
        viewport(ui, outer) do |record|
          viewport(record, inner) do |cell|
            calls << inner
            cell.button("Open", focus_key: :open) {}
          end
        end
      end
      parent = root
      child = read(parent)
      assert_empty calls
      first = read(child)
      again = read(parent)
      assert_equal child.values_at("id", "owner"), again.values_at("id", "owner")
      assert_equal first["focus_key"], read(again)["focus_key"]
      rebuilt = read(root)
      assert_equal child["id"], rebuilt["id"]
      assert_equal first["focus_key"], read(rebuilt)["focus_key"]
      assert_equal [inner] * 3, calls
      @app.close
    end
  end

  def test_reordered_rows_isolate_siblings_and_evict_old_scopes
    rows = %w[a b c]
    clicks = []
    @app = GPUI::Session.new do |ui|
      ui.uniform_list(count: 3, item_key: ->(i) { rows[i] }) do |row, i|
        name = rows[i]
        row.column do |column|
          2.times do |j|
            column.container_query(focus_key: j) do |panel|
              panel.button("Choose") { clicks << [name, j] }
            end
          end
        end
      end
    end
    parent = root
    read_pair = ->(start) { JSON.parse(@app.list_items(0, parent["generation"], start, start + 2)).flat_map { |n| n["children"] } }
    a, b, c, d = read_pair.call(0)
    assert_equal 4, [a, b, c, d].map { |v| v["id"] }.uniq.size
    stale = read(a)["id"]
    rows.reverse!
    swapped = read_pair.call(0)
    assert_equal c["id"], swapped[2]["id"]
    assert_nil read(a)
    assert_nil read(b)
    @app.snapshot(stale)
    assert_empty clicks
    40.times { read(root) }
    assert_operator @app.instance_variable_get(:@lists).to_a.size, :<=, 3
  end

  def test_nested_state_mount_remeasurement_cleanup_and_failure
    state = GPUI::ListState.new(count: 3)
    handle = GPUI::UniformListScrollHandle.new
    fail_row = false
    @app = GPUI::Session.new do |ui|
      ui.list(count: 3) do |item, i|
        item.row do |panel|
          if i.zero?
            panel.list(state:) { |cell| cell.text("Row") }
            panel.uniform_list(count: 2, track_scroll: handle) { |cell| cell.text("Card") }
          elsif fail_row
            raise "failed"
          else
            panel.text("Other")
          end
        end
      end
    end
    parent = root
    variable, uniform = read(parent).fetch("children")
    assert_equal "Row", read(variable)["content"]
    assert_equal "Card", read(uniform)["content"]
    updated = read(parent).fetch("children")
    assert_equal variable["variable"]["slot"], updated[0]["variable"]["slot"]
    assert_equal uniform["uniform"]["owner"], updated[1]["uniform"]["owner"]
    fail_row = true
    assert_raises(RuntimeError) { @app.list_items(0, parent["generation"], 0, 2) }
    assert_nil read(variable)
    assert_nil read(uniform)
    assert_nil state.instance_variable_get(:@owner)
    assert_nil handle.instance_variable_get(:@binding)
    assert_equal "Row", read(read(parent)["children"].first)["content"]
    fail_row = false
    read(parent, 2)
    assert_nil state.instance_variable_get(:@owner)
    assert_nil handle.instance_variable_get(:@binding)
  end

  def test_recursive_render_fails_without_unbounded_mounts
    call = nil
    call = ->(ui, *) { ui.container_query(&call) }
    @app = GPUI::Session.new { |ui| ui.container_query(&call) }
    assert_raises(ArgumentError) { read(root) }
  end

  def test_late_batch_preserves_focus_and_unacknowledged_scroll
    handles = Array.new(2) { GPUI::UniformListScrollHandle.new }
    @app = GPUI::Session.new do |ui|
      ui.list(count: 2) do |row, i|
        row.uniform_list(count: 5, track_scroll: handles[i]) do |cell|
          cell.button("Focus") {}
        end
      end
    end
    old = read(root, 1)
    focus = read(old)["focus_key"]
    handles[1].scroll_to_item(3)
    parent = root
    read(parent, 0)
    late = JSON.parse(@app.list_items(0, parent["generation"], 1, 2, false)).first
    assert_equal old["id"], late["id"]
    assert_equal focus, read(late)["focus_key"]
    assert_equal 3, late.dig("uniform", "command", "index")
  end

  def test_nested_provider_rebinds_and_releases_on_row_eviction
    file = File.expand_path("../examples/gpui/media/ridge-00.png", __dir__)
    store = GPUI::ImageStore.new
    provider = GPUI::ImageProvider.new(store:) { |_| file }
    @app = GPUI::Session.new do |ui|
      ui.list(count: 2) do |row, index|
        if index.zero?
          row.container_query { |panel| panel.image(:cover, cache: provider) }
        else
          row.text("Empty")
        end
      end
    end
    parent = root
    @app.start
    first = read(read(parent)).fetch("provider")
    refute_nil store.instance_variable_get(:@owner)
    second = read(read(root)).fetch("provider")
    assert_equal first.fetch("owner"), second.fetch("owner")
    read(root, 1)
    assert_nil store.instance_variable_get(:@owner)
  end

  def test_duplicate_mount_error_does_not_unbind_a_live_sibling
    state = GPUI::ListState.new(count: 3)
    @app = GPUI::Session.new do |ui|
      ui.list(state:) { |cell| cell.text("Root") }
      ui.container_query do |panel|
        panel.list(state:) { |cell| cell.text("Nested") }
      end
    end
    first, duplicate = JSON.parse(@app.snapshot)["children"]
    2.times { assert_raises(ArgumentError) { read(duplicate) } }
    assert_equal "Root", read(first)["content"]
    @app.close
    assert_nil state.instance_variable_get(:@owner)
  end

  def test_flattened_duplicate_declarations_still_reject_reentrant_list_requests
    recursive = true
    parent = nil
    @app = GPUI::Session.new do |ui|
      ui.list(count: 1) do |panel|
        read(parent) if recursive
        panel.text("OK")
      end
    end
    parent = root
    assert_raises(RuntimeError) { read(parent) }
    recursive = false
    assert_equal "OK", read(parent)["content"]
  end
end
