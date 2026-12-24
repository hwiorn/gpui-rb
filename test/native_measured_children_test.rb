# frozen_string_literal: true
# allium:GPUI/ScopeComposition
require "minitest/autorun"
require "gpui"

class NativeMeasuredChildrenTest < Minitest::Test
  def generation(session)
    JSON.parse(session.snapshot).dig("children", 0, "generation")
  end

  def test_query_composes_measured_siblings_and_retires_old_callbacks
    clicks = []
    session = GPUI::Session.new do |ui|
      ui.container_query(fractional: true) do |box, width|
        box.text("Chart")
        box.div(display: :row) do |row|
          row.interactive(on_press: ->(e) { clicks << [width, e.x] }) do |face|
            face.measured_canvas(prepaint: ->(b) { b.width / 2 }) do |pen, box, half|
              pen.rect(0, 0, half, box.height, fill: "#265fa8")
            end
          end
          row.button("Reset") { clicks << :reset }
        end
      end
    end
    gen = generation(session)
    tree = JSON.parse(session.container_content(0, gen, 102.5, 25.5))
    assert_equal "column", tree["kind"]
    surface, button = tree.dig("children", 1, "children")
    assert_equal %w[interactive button], [surface["kind"], button["kind"]]
    canvas = surface.dig("child", "children", 0)
    args = [canvas.fetch("hook"), gen, [10, 5, 80.5, 25.5]]
    session.canvas_prepaint(*args)
    assert_equal 40.25, JSON.parse(session.canvas_paint(*args)).dig("shapes", 0, "width")
    session.canvas_prepaint(*args)
    next_tree = JSON.parse(session.container_content(0, gen, 220.5, 25.5))
    assert_nil session.canvas_paint(*args)
    session.pointer(surface["id"], :press, [2, 3, 0, 0], :left, 0)
    assert_empty clicks
    session.pointer(next_tree.dig("children", 1, "children", 0, "id"), :press, [7, 2, 0, 0], :left, 0)
    assert_equal [[220.5, 7]], clicks
  ensure
    session&.close
  end

  def test_shared_lazy_surfaces_scope_keys_clicks_and_hooks_to_rows
    %i[list uniform_list].each do |method|
      hits = []
      session = GPUI::Session.new do |ui|
        ui.public_send(method, count: 10) do |row, i|
          row.div(display: :row, prepaint_order: ->(_) { [1, 0] }) do |part|
            part.interactive(focus_key: :chart, on_key_down: ->(e) { hits << [i, e.key] }) do |face|
              face.measured_canvas { |pen, _| pen.circle(4, 4, 2, fill: "#265fa8") }
            end
            part.div(on_click: -> { hits << i }) { |d| d.text("Select") }
          end
        end
      end
      gen = generation(session)
      first, second = JSON.parse(session.list_items(0, gen, 0, 2))
      assert_equal [1, 0], session.layer_order(first.fetch("hook"), gen)
      refute_equal first.dig("children", 0, "focus_slot"), second.dig("children", 0, "focus_slot")
      third = JSON.parse(session.list_items(0, gen, 3, 4)).first
      session.key(first.dig("children", 0, "id"), :key_down, "x")
      session.div_click(second.dig("children", 1, "click"))
      assert_empty hits
      session.key(third.dig("children", 0, "id"), :key_down, "y")
      assert_equal [[3, "y"]], hits
      session.close
    end
  end

  def test_remeasurement_retires_canvas_state_subscriptions
    points = GPUI.state(3)
    session = GPUI::Session.new do |ui|
      ui.container_query do |box, width|
        if width < 100
          box.text("Compact")
        else
          box.measured_canvas { |pen| pen.circle(10, 10, points.value, fill: "#265fa8") }
        end
      end
    end
    gen = generation(session)
    session.start
    node = JSON.parse(session.container_content(0, gen, 150, 40))
    args = [node.fetch("hook"), gen, [0, 0, 150, 40]]
    session.canvas_prepaint(*args)
    refute_nil session.canvas_paint(*args)
    points.value = 4
    refute_nil session.poll
    gen = generation(session)
    node = JSON.parse(session.container_content(0, gen, 150, 40))
    args = [node.fetch("hook"), gen, [0, 0, 150, 40]]
    session.canvas_prepaint(*args)
    refute_nil session.canvas_paint(*args)
    session.container_content(0, gen, 90, 40)
    points.value = 5
    assert_nil session.poll
  ensure
    session&.close
  end

  def test_clickable_canvas_in_a_query
    hits = []
    session = GPUI::Session.new do |ui|
      ui.container_query do |q, width|
        q.div(on_click: -> { hits << width }) { |d| d.measured_canvas { |pen| pen.circle(5, 5, 2, fill: "#265fa8") } }
      end
    end
    node = JSON.parse(session.container_content(0, generation(session), 100, 30))
    session.div_click(node.fetch("click"))
    assert_equal [100], hits
  ensure
    session&.close
  end

  def test_lazy_fields_and_sliders_follow_their_record_and_expire
    %i[uniform_list list].each do |kind|
      names = [GPUI.state("Red"), GPUI.state("Blue")]
      levels = [GPUI.state(2), GPUI.state(5)]
      session = GPUI::Session.new do |ui|
        ui.public_send(kind, count: 2) do |item, index|
          item.column do |row|
            row.input(names[index])
            row.slider("Level", levels[index], min: 0, max: 10)
          end
        end
      end
      gen = generation(session)
      read = ->(index) { JSON.parse(session.list_items(0, gen, index, index + 1)).first.fetch("children") }
      old = read.call(0).first.fetch("id")
      assert_equal old, read.call(0).first.fetch("id")
      field = read.call(1).first
      assert_raises(IndexError) { session.edit(old, "stale") }
      updated = session.edit(field.fetch("id"), "New")
      assert_equal %w[Red New], names.map(&:value)
      gen = JSON.parse(updated).dig("children", 0, "generation")
      assert_equal field.fetch("id"), read.call(1).first.fetch("id")
      session.key(read.call(1).last.dig("children", 1, "id"), :key_down, "right")
      assert_equal [2, 6], levels.map(&:value)
      session.close
    end
  end

  def test_query_rejects_concurrent_input_ownership_only
    name = GPUI.state("Morgan")
    session = GPUI::Session.new do |ui|
      ui.input(name)
      ui.container_query { |panel| panel.input(name) }
    end
    gen = JSON.parse(session.snapshot).dig("children", 1, "generation")
    error = assert_raises(ArgumentError) { session.container_content(0, gen, 120, 40) }
    assert_equal "duplicate input state", error.message
  ensure
    session&.close
  end

  def test_nested_image_buttons_and_bytes_use_local_tokens
    data = File.binread(File.expand_path("../examples/gpui/media/ridge-01.png", __dir__))
    log = []
    session = GPUI::Session.new do |ui|
      ui.container_query do |panel, width|
        retry_panel = panel.image_content { |status| status.button("Retry") { log << width } }
        panel.image_bytes(data, fallback: retry_panel)
      end
    end
    gen = generation(session)
    read = ->(width) { JSON.parse(session.container_content(0, gen, width, 40)) }
    first = read.call(80)
    second = read.call(100)
    assert_equal first["id"], second["id"]
    assert_equal data, [first.fetch("bytes")].pack("H*")
    old = first.dig("fallback", "children", 0, "id")
    current = second.dig("fallback", "children", 0, "id")
    refute_equal old, current
    session.update(old)
    assert_empty log
    gen = generation(session)
    session.update(read.call(110).dig("fallback", "children", 0, "id"))
    assert_equal [110], log
  ensure
    session&.close
  end

  def test_semantic_links_and_custom_hooks_are_owned_by_visible_rows
    clicked = []
    painter = GPUI::Interactivity.new(request_layout: ->(_) { [42, 12] }) {}
    session = GPUI::Session.new do |ui|
      ui.list(count: 3) do |row, index|
        row.accessible(GPUI::Accessibility.node(:group, label: "Group")) do |group|
          group.interactive_text { |line| line.link("Open") { clicked << index } }
          group.custom_element(key: :chart, interactivity: painter)
        end
      end
    end
    gen = generation(session)
    read = ->(index) { JSON.parse(session.list_items(0, gen, index, index + 1)).first.dig("child", "children") }
    link, custom = read.call(0)
    assert_equal "custom_element", custom["kind"]
    read.call(1)
    assert_nil session.custom_layout(custom.fetch("hook"), gen, {})
    session.update(link.dig("links", 0, "id"))
    assert_empty clicked
    gen = generation(session)
    session.update(read.call(2).first.dig("links", 0, "id"))
    assert_equal [2], clicked
  ensure
    session&.close
  end

  def test_failed_batch_releases_fields_before_retry
    field = GPUI.state("One")
    session = GPUI::Session.new do |ui|
      ui.list(count: 2) do |row, index|
        raise "bad row" if index == 1

        row.input(field)
      end
    end
    gen = generation(session)
    previous = JSON.parse(session.list_items(0, gen, 0, 1)).first.fetch("id")
    assert_raises(RuntimeError) { session.list_items(0, gen, 0, 2) }
    assert_raises(IndexError) { session.edit(previous, "Expired") }
    assert_equal "One", field.value
  ensure
    session&.close
  end

  def test_row_scoped_text_metrics_cache_pixels_and_tooltip_actions
    events = []
    pixels = GPUI::CachePixels.new(width: 1, height: 1, bgra: "1234")
    session = GPUI::Session.new do |ui|
      ui.uniform_list(count: 4) do |item, index|
        item.column do |row|
          tip = GPUI.tooltip(description: "Actions", hoverable: true) do |panel|
            panel.button("More") { events << [:more, index] }
          end
          row.interactive_text { |text| text.link("Open", tooltip: tip) { events << index } }
          row.cached_image(pixels)
          row.text_layout("One", id: "title") { |metrics| events << [:measure, index, metrics.length] }
        end
      end
    end
    gen = generation(session)
    read = ->(index) { JSON.parse(session.list_items(0, gen, index, index + 1)).first.fetch("children") }
    first, pixels_node, stale = read.call(0)
    assert_equal "31323334", pixels_node.fetch("bgra")
    tip_id = ->(link) { link.dig("links", 0, "tooltip", "child", "children", 0, "id") }
    refute_nil tip_id.call(first)
    link, _, probe = read.call(1)
    refute_equal probe["id"], stale["id"]
    assert_nil session.report_text(stale["id"], stale["request"], "stale")
    session.update(tip_id.call(first))
    assert_empty events
    gen = generation(session)
    link, _, probe = read.call(1)
    session.update(tip_id.call(link))
    assert_equal [[:more, 1]], events
    gen = generation(session)
    probe = read.call(2).last
    wire = JSON.generate(bounds: [0, 0, 20, 14], line_height: 14, length: 3, text: "One", wrapped_text: "One",
                         lines: [], positions: [], line_indices: [], hits: [])
    frame = session.report_text(probe["id"], probe["request"], wire)
    assert_equal [:measure, 2, 3], events.last
    gen = JSON.parse(frame).dig("patch", 0, 1, "generation")
    same = read.call(2).last
    assert_equal probe["request"], same["request"]
    assert_nil session.report_text(same["id"], same["request"], wire)
  ensure
    session&.close
  end

  def test_lazy_link_hover_survives_refresh_without_duplicate_notifications
    log = []
    session = GPUI::Session.new do |ui|
      ui.container_query do |box|
        box.interactive_text { |text| text.link("Docs", on_hover: ->(entered) { log << entered }) {} }
      end
    end
    gen = generation(session)
    %w[enter enter leave].each do |phase|
      link = JSON.parse(session.container_content(0, gen, 90, 40)).fetch("links").first
      gen = JSON.parse(session.snapshot(link.fetch(phase))).dig("children", 0, "generation")
    end
    assert_equal [true, false], log
  ensure
    session&.close
  end

  def test_lazy_button_accessibility_actions_retire_on_eviction
    log = []
    session = GPUI::Session.new do |ui|
      ui.list(count: 3) do |row, index|
        info = GPUI::Accessibility.node(:button, actions: { click: -> { log << index } })
        row.button("Choose", a11y: info) {}
      end
    end
    gen = generation(session)
    action = ->(i) { JSON.parse(session.list_items(0, gen, i, i + 1)).first.dig("a11y", "actions", "click") }
    before = action.call(0)
    current = action.call(1)
    assert_nil session.accessibility_action(before, "{}")
    session.accessibility_action(current, "{}")
    assert_equal [1], log
  ensure
    session&.close
  end
end
