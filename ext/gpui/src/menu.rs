use super::{Node, View, input};
use gpui::{Action, App, Context, Global, KeyBinding, Menu, MenuItem, OsAction, Window};
use serde::Deserialize;
use std::collections::HashSet;

/// The key Ruby gives a command without a shortcut. It is never bound.
const UNBOUND: &str = "command:";

/// The menus in use, kept because GPUI can only replace all of them.
#[derive(Default)]
struct Installed {
    menus: Vec<Definition>,
    dock: Option<Definition>,
}

impl Global for Installed {}

#[derive(Clone, Debug, PartialEq, Action)]
#[action(namespace = gpui_rb, no_json)]
pub(super) struct Invoke {
    shortcut: String,
}

impl Invoke {
    pub(super) fn new(shortcut: &str) -> Self {
        Self {
            shortcut: shortcut.to_owned(),
        }
    }
}

#[derive(Clone, Deserialize, PartialEq)]
pub(super) struct Definition {
    title: String,
    items: Vec<Entry>,
}

#[derive(Clone, Deserialize, PartialEq)]
#[serde(tag = "kind", rename_all = "lowercase")]
enum Entry {
    Separator,
    Submenu(Definition),
    Services {
        title: String,
    },
    Edit {
        title: String,
        action: Edit,
    },
    Item {
        title: String,
        command: String,
        shortcut: String,
        disabled: bool,
        #[serde(default)]
        checked: bool,
    },
}

#[derive(Clone, Copy, Deserialize, PartialEq)]
#[serde(rename_all = "snake_case")]
enum Edit {
    Undo,
    Redo,
    Cut,
    Copy,
    Paste,
    SelectAll,
}

impl Edit {
    fn item(self, title: String) -> MenuItem {
        match self {
            Self::Undo => MenuItem::os_action(title, input::Undo, OsAction::Undo),
            Self::Redo => MenuItem::os_action(title, input::Redo, OsAction::Redo),
            Self::Cut => MenuItem::os_action(title, input::Cut, OsAction::Cut),
            Self::Copy => MenuItem::os_action(title, input::Copy, OsAction::Copy),
            Self::Paste => MenuItem::os_action(title, input::Paste, OsAction::Paste),
            Self::SelectAll => MenuItem::os_action(title, input::SelectAll, OsAction::SelectAll),
        }
    }
}

impl Definition {
    /// Mark the items of a command and return whether there are any.
    fn check(&mut self, wanted: &str, mark: bool) -> bool {
        let mut found = false;
        for entry in &mut self.items {
            match entry {
                Entry::Submenu(sub) => found |= sub.check(wanted, mark),
                Entry::Item {
                    command, checked, ..
                } if command == wanted => {
                    *checked = mark;
                    found = true;
                }
                _ => {}
            }
        }
        found
    }

    fn build(self, keys: &mut HashSet<String>) -> Menu {
        Menu::new(self.title).items(self.items.into_iter().map(|entry| match entry {
            Entry::Separator => MenuItem::separator(),
            Entry::Submenu(sub) => MenuItem::submenu(sub.build(keys)),
            Entry::Services { title } => {
                MenuItem::os_submenu(title, gpui::SystemMenuType::Services)
            }
            Entry::Edit { title, action } => action.item(title),
            Entry::Item {
                title,
                shortcut,
                disabled,
                checked,
                ..
            } => {
                if disabled {
                    MenuItem::action(title, gpui::NoAction)
                        .disabled(true)
                        .checked(checked)
                } else {
                    if !shortcut.starts_with(UNBOUND) {
                        keys.insert(shortcut.clone());
                    }
                    MenuItem::action(title, Invoke { shortcut }).checked(checked)
                }
            }
        }))
    }
}

pub(super) fn install(definitions: Vec<Definition>, cx: &mut App) -> Result<(), String> {
    if definitions.is_empty() {
        return Ok(());
    }
    cx.default_global::<Installed>().menus = definitions.clone();
    let mut keys = HashSet::new();
    let menus: Vec<Menu> = definitions
        .into_iter()
        .map(|d| d.build(&mut keys))
        .collect();
    let bindings = keys
        .into_iter()
        .map(|shortcut| {
            KeyBinding::load(
                &shortcut,
                Box::new(Invoke::new(&shortcut)),
                None,
                false,
                None,
                cx,
            )
            .map_err(|error| format!("invalid menu shortcut {shortcut}: {error}"))
        })
        .collect::<Result<Vec<_>, _>>()?;
    cx.bind_keys(bindings);
    cx.set_menus(menus);
    Ok(())
}

/// Show or remove the mark of every item that runs this command.
pub(super) fn check(command: &str, mark: bool, cx: &mut App) -> Result<(), String> {
    let installed = cx.default_global::<Installed>();
    let mut found = false;
    for definition in installed.menus.iter_mut().chain(&mut installed.dock) {
        found |= definition.check(command, mark);
    }
    if !found {
        return Err(format!("no menu item runs the command {command}"));
    }
    let (menus, dock) = (installed.menus.clone(), installed.dock.clone());
    // The shortcuts are bound already and do not change with a mark.
    let mut keys = HashSet::new();
    if !menus.is_empty() {
        let menus: Vec<Menu> = menus
            .into_iter()
            .map(|menu| menu.build(&mut keys))
            .collect();
        cx.set_menus(menus);
    }
    if let Some(dock) = dock {
        cx.set_dock_menu(dock.build(&mut keys).items);
    }
    Ok(())
}

pub(super) fn install_dock(definition: Option<Definition>, cx: &mut App) {
    let Some(definition) = definition else {
        return;
    };
    cx.default_global::<Installed>().dock = Some(definition.clone());
    // Views already handle command shortcuts, so the dock needs no key bindings.
    cx.set_dock_menu(definition.build(&mut HashSet::new()).items);
    // An inactive application has no active window to receive the command.
    cx.on_action(|action: &Invoke, cx| {
        if cx.active_window().is_some() {
            return;
        }
        let front = cx
            .window_stack()
            // Minimized windows can be missing from the platform's stack.
            .filter(|windows| !windows.is_empty())
            .unwrap_or_else(|| cx.windows())
            .into_iter()
            .find_map(|handle| handle.downcast::<View>());
        if let Some(handle) = front {
            // The window can close before a queued command reaches it.
            let _ = handle.update(cx, |view, window, cx| view.invoke_menu(action, window, cx));
        }
    });
}

impl View {
    pub(super) fn invoke_menu(
        &mut self,
        action: &Invoke,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let Node::Root { shortcuts, .. } = &self.root else {
            return;
        };
        if let Some(&id) = shortcuts.get(&action.shortcut) {
            cx.stop_propagation();
            window.prevent_default();
            self.activate(id, window, cx);
        }
    }
}
