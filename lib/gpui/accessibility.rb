# frozen_string_literal: true

module GPUI
  class Accessibility
    MAX_NODES = 65_536
    attr_reader :metadata, :actions, :children, :depth, :node_count
    private attr_reader :handlers

    Request = Data.define(:action, :target_id, :kind, :data)

    class RequestHandler
      def initialize(action, target_id, callback)
        @action = action
        @target_id = target_id
        @callback = callback
      end

      def call(data = nil)
        if data.is_a?(Hash)
          unless data.size == 2 && data["kind"].is_a?(String) && data.key?("data")
            raise ArgumentError, "invalid accessibility request envelope"
          end
          tag = data.fetch("kind")
          data = data.fetch("data")
        end
        kind = case data
               when nil then :none
               when Float then :numeric_value if data.finite?
               when Integer then :custom_action if data.between?(-2**31, 2**31 - 1)
               when String
                 case tag
                 when "scroll_unit" then :scroll_unit if %w[item page].include?(data)
                 when "scroll_hint" then :scroll_hint if %w[top_left bottom_right top_edge bottom_edge left_edge right_edge].include?(data)
                 else :value
                 end
               when Array
                 if data.size == 2 && data.all? { |point| point.is_a?(Array) && point.size == 2 && point.all? { |n| n.is_a?(Integer) && n.between?(0, 2**64 - 1) } }
                   data.each(&:freeze)
                   :set_text_selection
                 elsif data.size == 2 && data.all? { |n| n.is_a?(Float) && n.finite? }
                   tag == "set_scroll_offset" ? :set_scroll_offset : :scroll_to_point
                 end
               end
        raise ArgumentError, "invalid accessibility request" unless kind && (!tag || tag == kind.to_s)

        @callback.call(Request.new(@action, @target_id, kind, data.freeze))
      end
    end
    private_constant :RequestHandler

    ROLES = %i[
      unknown text_run cell label image link row list_item list_marker tree_item list_box_option
      menu_item menu_list_option paragraph check_box radio_button text_input button default_button
      pane row_header column_header row_group list table layout_table_cell layout_table_row
      layout_table switch menu multiline_text_input search_input date_input date_time_input
      week_input month_input time_input email_input number_input password_input phone_number_input
      url_input abbr alert alert_dialog application article audio banner blockquote canvas caption
      caret code color_well combo_box editable_combo_box complementary comment content_deletion
      content_insertion content_info definition description_list details dialog disclosure_triangle
      document embedded_object emphasis feed figure_caption figure footer form grid grid_cell group
      header heading iframe iframe_presentational ime_candidate keyboard legend line_break list_box
      log main mark marquee math menu_bar menu_item_check_box menu_item_radio menu_list_popup meter
      navigation note plugin_object progress_indicator radio_group region root_web_area ruby
      ruby_annotation scroll_bar scroll_view search section section_footer section_header slider
      spin_button splitter status strong suggestion svg_root tab tab_list tab_panel term time timer
      title_bar toolbar tooltip tree tree_grid video web_view window pdf_actionable_highlight
      pdf_root graphics_document graphics_object graphics_symbol doc_abstract doc_acknowledgements
      doc_afterword doc_appendix doc_back_link doc_biblio_entry doc_bibliography doc_biblio_ref
      doc_chapter doc_colophon doc_conclusion doc_cover doc_credit doc_credits doc_dedication
      doc_endnote doc_endnotes doc_epigraph doc_epilogue doc_errata doc_example doc_footnote
      doc_foreword doc_glossary doc_gloss_ref doc_index doc_introduction doc_note_ref doc_notice
      doc_page_break doc_page_footer doc_page_header doc_page_list doc_part doc_preface doc_prologue
      doc_pullquote doc_qna doc_subtitle doc_tip doc_toc list_grid terminal
    ].freeze
    ACTIONS = %i[
      click focus blur collapse expand custom_action decrement increment hide_tooltip show_tooltip
      replace_selected_text scroll_down scroll_left scroll_right scroll_up scroll_into_view
      scroll_to_point set_scroll_offset set_text_selection
      set_sequential_focus_navigation_starting_point set_value show_context_menu
    ].freeze

    def self.node(role, id: nil, label: nil, description: nil, keyshortcuts: nil, active_descendant: nil,
                  selected: nil, expanded: nil, toggled: nil, numeric_value: nil, min: nil, max: nil, step: nil,
                  value: nil, placeholder: nil, orientation: nil, level: nil, position_in_set: nil,
                  size_of_set: nil, row_index: nil, column_index: nil, row_count: nil, column_count: nil,
                  disabled: false, children: [], actions: {}, requests: {}, active_child: nil)
      raise ArgumentError, "unsupported accessibility role" unless ROLES.include?(role)
      raise TypeError, "expected boolean disabled" unless disabled.equal?(true) || disabled.equal?(false)
      raise TypeError, "expected action hash" unless actions.is_a?(Hash)
      raise TypeError, "expected request hash" unless requests.is_a?(Hash)
      raise ArgumentError, "duplicate accessibility handler" unless (requests.keys & actions.keys).empty?
      actions.merge(requests).each do |key, callback|
        raise ArgumentError, "unsupported accessibility action" unless ACTIONS.include?(key)
        raise TypeError, "expected action callback" unless callback.is_a?(Proc)
      end
      strings = { id:, active_child:, label:, description:, keyshortcuts:, value:, placeholder: }.compact.transform_values do |text|
        raise TypeError, "expected string" unless text.is_a?(String)
        unless [Encoding::UTF_8, Encoding::US_ASCII].include?(text.encoding) && text.valid_encoding? && !text.include?("\0")
          raise ArgumentError, "expected UTF-8 text without NUL"
        end
        text.dup.freeze
      end
      raise ArgumentError, "empty accessible ID" if id&.empty?
      flags = { active_descendant:, selected:, expanded:, toggled: }.compact
      flags.each do |key, state|
        next if state.equal?(true) || state.equal?(false) || (key == :toggled && state == :mixed)

        raise TypeError, "invalid accessible state"
      end
      raise ArgumentError, "invalid orientation" unless [nil, :horizontal, :vertical].include?(orientation)

      numbers = { numeric_value:, min:, max:, step: }.compact
      numbers.each_value do |n|
        raise ArgumentError, "expected finite number" unless (n.is_a?(Float) || n.is_a?(Integer)) && n.to_f.finite?
      end
      raise ArgumentError, "invalid numeric range" if min && max && min > max
      raise ArgumentError, "step must be positive" if step && step <= 0
      if numeric_value && ((min && numeric_value < min) || (max && numeric_value > max))
        raise ArgumentError, "value outside numeric range"
      end
      indices = { level:, position_in_set:, size_of_set:, row_index:, column_index:, row_count:, column_count: }.compact
      indices.each do |key, n|
        first = %i[level position_in_set].include?(key) ? 1 : 0
        raise ArgumentError, "invalid #{key}" unless n.is_a?(Integer) && n.between?(first, 0xffff_ffff)
      end
      if position_in_set && size_of_set && position_in_set > size_of_set
        raise ArgumentError, "invalid position in set"
      end

      raise TypeError, "expected accessible children" unless children.is_a?(Array)
      ids = {}
      leaves = children.map do |child|
        raise TypeError, "expected accessible child" unless child.is_a?(Accessibility)
        data = child.metadata
        key = data[:id]
        unless key && !ids[key] && !data[:active_descendant] && (child.actions.keys & %i[focus blur]).empty?
          raise ArgumentError, "synthetic children require unique sibling IDs and cannot take focus"
        end
        ids[key] = true
        data
      end
      if active_child && !leaves.any? { |child| child[:id] == active_child && !child[:disabled] }
        raise ArgumentError, "active_child must name an enabled direct synthetic child"
      end
      metadata = { role:, orientation: }.compact.merge(strings, flags, numbers, indices)
      metadata[:disabled] = true if disabled
      metadata[:children] = leaves.freeze unless leaves.empty?
      handlers = requests.to_h do |action, callback|
        [action, RequestHandler.new(action, strings[:id], callback)]
      end
      new(metadata, actions.dup, children.dup, handlers)
    end

    def self.switch(toggled)
      raise TypeError, "expected boolean switch state" unless toggled.equal?(true) || toggled.equal?(false)

      new({ role: :switch, toggled: }, {})
    end

    def self.spin_button(value:, min:, on_increment:, on_decrement:)
      unless [value, min].all? { |n| (n.is_a?(Integer) || n.is_a?(Float)) && n.to_f.finite? } && value >= min
        raise ArgumentError, "expected finite spin value at or above minimum"
      end
      raise TypeError, "expected action callbacks" unless on_increment.is_a?(Proc) && on_decrement.is_a?(Proc)

      new({ role: :spin_button, value:, min: }, { increment: on_increment, decrement: on_decrement })
    end

    def initialize(metadata, actions, children = [], requests = {})
      @handlers = requests.empty? ? actions : actions.merge(requests).freeze
      @children = children.freeze
      @node_count = 1 + children.sum(&:node_count)
      raise ArgumentError, "accessibility node budget exceeded" if @node_count > MAX_NODES

      @depth = 1 + (children.map(&:depth).max || 0)
      @metadata = metadata.freeze
      @actions = actions.freeze
      freeze
    end
    private_class_method :new
  end

  Accessible = Data.define(:a11y, :child)
  TabGroup = Data.define(:tab_index, :child)

  class Builder
    def accessible(info, &block)
      raise TypeError, "expected accessibility metadata" unless info.is_a?(Accessibility)

      append(Accessible.new(info, Builder.layout(:column, 0, @button_style, Style.new, &block)))
    end

    def tab_group(index, gap: 6, &block)
      raise ArgumentError, "invalid tab group index" unless index.is_a?(Integer) && index.between?(0, 65_535)

      append(TabGroup.new(index, Builder.layout(:row, gap, @button_style, Style.new, &block)))
    end
  end

  def self.dispatch_accessibility(route, id, data)
    @windows.fetch(route).accessibility_action(id, data)
  rescue Exception => error
    @callback_error ||= error
    raise
  end
  private_class_method :dispatch_accessibility

  class Session
    def accessibility_action(id, data)
      return if @desktop.closed? || id < FIRST_AUXILIARY_ACTION
      callback = auxiliary_action(id)
      return unless callback

      in_window do
        if callback.is_a?(Proc) && callback.arity.zero?
          callback.call
        else
          payload = JSON.parse(data)
          payload = payload.fetch("data") if payload.is_a?(Hash) && callback.is_a?(Proc)
          callback.call(payload)
        end
      end
      interaction_update
    end

    private

    def accessible_button(node, id)
      info = node.a11y
      accessible_metadata(info, virtual: id >= FIRST_LIST_BUTTON && !@lazy_visuals, disabled: node.disabled)
    end

    def accessible_metadata(info, virtual: false, disabled: false)
      disabled ||= info.metadata[:disabled]
      metadata = accessible_properties(info, virtual, disabled)
      return metadata if info.children.empty?

      # Preserve the compact legacy shape for shallow frames. A deeper tree
      # uses parent-first rows instead of recursively nested JSON and hashes.
      if info.depth <= 8
        children = info.children.map { |child| accessible_metadata(child, virtual:, disabled:) }
        return metadata.merge(children:)
      end

      queue = [[info, disabled]]
      rows = []
      queue.each_with_index do |(parent, muted), parent_index|
        parent.children.each do |child|
          raise ArgumentError, "cyclic accessibility tree" if queue.size >= info.node_count

          blocked = muted || child.metadata[:disabled]
          rows << accessible_properties(child, virtual, blocked).merge(parent: parent_index)
          queue << [child, blocked]
        end
      end
      metadata.merge(children: rows)
    end

    def accessible_properties(info, virtual, disabled)
      metadata = info.metadata.except(:children)
      return metadata if disabled
      handlers = info.__send__(:handlers)
      return metadata if handlers.empty?
      raise ArgumentError, "accessibility actions require a non-virtual button" if virtual

      actions = handlers.transform_values { |action| register_action(action) }
      return metadata.merge(actions) if metadata[:value].is_a?(Numeric)

      metadata.merge(actions:)
    end

    def encode_accessible(node)
      key = node.a11y.metadata[:id]
      if key
        raise ArgumentError, "duplicate accessible wrapper ID" if @accessible_keys.key?(key)

        @accessible_keys[key] = true
      end
      id = key || (@accessible_id += 1)
      { kind: :accessible, id:, a11y: accessible_metadata(node.a11y), child: encode(node.child) }
    end
  end
end
