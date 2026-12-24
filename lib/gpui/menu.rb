# frozen_string_literal: true

module GPUI
  class Menu
    EDIT_TITLES = { undo: "Undo", redo: "Redo", cut: "Cut", copy: "Copy", paste: "Paste", select_all: "Select All" }.freeze
    private_constant :EDIT_TITLES

    def self.disabled_shortcuts(menus)
      enabled = {}
      entries = menus.dup
      until entries.empty?
        item = entries.pop
        case item[:kind]
        when :submenu then entries.concat(item.fetch(:items))
        when :item then enabled[item.fetch(:shortcut)] ||= !item.fetch(:disabled)
        end
      end
      enabled.reject { |_, active| active }.keys
    end

    def self.build(title, shortcuts)
      raise ArgumentError, "menu requires a block" unless block_given?

      menu = new(shortcuts)
      yield menu
      menu.finish(title)
    end

    def initialize(shortcuts)
      @shortcuts = shortcuts
      @items = []
    end

    def item(title, command, disabled: false, checked: false)
      raise TypeError, "expected Symbol command" unless command.is_a?(Symbol)
      raise TypeError, "expected boolean disabled" unless [true, false].include?(disabled)
      raise TypeError, "expected boolean checked" unless [true, false].include?(checked)

      @items << { kind: :item, title: label(title), command: command.name,
                  shortcut: @shortcuts.fetch(command), disabled:, **(checked ? { checked: } : {}) }.freeze
      self
    end

    # A standard action of the focused text field.
    def edit(action, title = EDIT_TITLES[action])
      raise ArgumentError, "expected #{EDIT_TITLES.keys.join(", ")}" unless EDIT_TITLES.key?(action)

      @items << { kind: :edit, action:, title: label(title) }.freeze
      self
    end

    def separator
      @items << { kind: :separator }.freeze
      self
    end

    # The macOS Services submenu. Other systems leave it out.
    def services(title = "Services")
      @items << { kind: :services, title: label(title) }.freeze
      self
    end

    def submenu(title, &block)
      @items << Menu.build(title, @shortcuts, &block)
      self
    end

    def finish(title)
      raise ArgumentError, "empty menu" unless @items.any? { |item| item[:kind] != :separator }

      { kind: :submenu, title: label(title), items: @items.freeze }.freeze
    end

    private

    def label(value)
      raise TypeError, "expected String title" unless value.is_a?(String)
      raise ArgumentError, "invalid menu title" if value.strip.empty? || value.include?("\0")

      value.dup.freeze
    end
  end

  class Commands
    def menu(title, &block)
      raise ArgumentError, "duplicate menu title" if menus.any? { |entry| entry[:title] == title }

      @menus = (menus + [Menu.build(title, menu_shortcuts, &block)]).freeze
      self
    end

    def menus
      @menus ||= [].freeze
    end

    attr_reader :dock

    def dock_menu(&block)
      raise ArgumentError, "duplicate dock menu" if @dock

      @dock = Menu.build("Dock", menu_shortcuts, &block)
      self
    end

    private

    def menu_shortcuts
      by_action = {}.compare_by_identity
      @bindings.each { |shortcut, entry| by_action[entry] = shortcut.freeze }
      @actions.transform_values { |entry| by_action.fetch(entry) }
    end
  end
end
