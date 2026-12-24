use super::*;

#[derive(Deserialize)]
pub(super) struct Table {
    id: usize,
    height: f32,
    count: usize,
    headers: Vec<String>,
    show_header: Option<bool>,
    #[serde(flatten)]
    columns: Columns,
    generation: Option<u64>,
    selected: Option<usize>,
    focus_slot: Option<usize>,
}

fn batch(route: u64, id: usize, first: usize, limit: usize) -> Result<Vec<Vec<String>>, String> {
    let ruby = Ruby::get().map_err(|e| e.to_string())?;
    let module: magnus::RModule = ruby
        .class_object()
        .const_get("GPUI")
        .map_err(|e| e.to_string())?;
    module
        .funcall("dispatch_rows", (route, id, first, limit))
        .map_err(|e| e.to_string())
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Alignment {
    Left,
    Center,
    Right,
}

#[derive(Clone, Default, Deserialize)]
struct Columns {
    #[serde(default)]
    widths: Vec<Option<f32>>,
    #[serde(default)]
    alignments: Vec<Alignment>,
}

const ROW_HEIGHT: f32 = 24.;

impl Columns {
    fn row(&self, cells: Vec<String>) -> Div {
        div()
            .flex()
            .w_full()
            .h(px(ROW_HEIGHT))
            .overflow_hidden()
            .children(cells.into_iter().enumerate().map(|(i, cell)| {
                let el = match self.widths.get(i) {
                    Some(Some(w)) => div().flex_none().w(px(*w)),
                    _ => div().flex_1(),
                };
                let el = match self.alignments.get(i) {
                    Some(Alignment::Left) => el.text_left(),
                    Some(Alignment::Center) => el.text_center(),
                    Some(Alignment::Right) => el.text_right(),
                    None => el,
                };
                el.truncate().child(cell)
            }))
    }
}

struct Navigation {
    focus: FocusHandle,
    scroll: UniformListScrollHandle,
    last: std::cell::Cell<Option<usize>>,
}

impl Navigation {
    fn reveal(&self, row: usize) {
        self.scroll.scroll_to_item(row, ScrollStrategy::Nearest);
        self.last.set(Some(row));
    }
}

impl Table {
    pub(super) fn element(
        &self,
        failure: WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let owner = cx.entity().downgrade();
        let generation = self.generation;
        let selected = self.selected;
        let id = self.id;
        let slot = self.focus_slot.unwrap_or(id);
        let header = self.show_header.unwrap_or(true).then(|| {
            self.columns
                .row(self.headers.clone())
                .font_weight(FontWeight::BOLD)
        });
        let columns = self.columns.clone();
        let nav = selected.zip(generation).map(|(row, token)| {
            let state = window.use_keyed_state(("table-navigation", slot), cx, |_, cx| {
                std::rc::Rc::new(Navigation {
                    focus: cx.focus_handle().tab_stop(true),
                    scroll: UniformListScrollHandle::new(),
                    last: std::cell::Cell::new(None),
                })
            });
            let nav = state.read(cx).clone();
            if nav.last.get() != Some(row) {
                nav.reveal(row);
            }
            (nav, row, token)
        });
        let focus = nav.as_ref().map(|(nav, _, _)| nav.focus.clone());
        let list_id = if selected.is_some() {
            ("bound-table", slot)
        } else {
            ("table", id)
        };
        let list = uniform_list(list_id, self.count, move |range, window, cx| {
            if !failure.failed() {
                match batch(
                    window.window_handle().window_id().as_u64(),
                    id,
                    range.start,
                    range.end,
                ) {
                    Ok(rows) => {
                        return range
                            .zip(rows)
                            .map(|(index, cells)| {
                                let line = columns.row(cells);
                                let Some(token) = generation else {
                                    return line.into_any_element();
                                };
                                let owner = owner.clone();
                                let focus = focus.clone();
                                line.id(("record", index))
                                    .cursor_pointer()
                                    .when(selected == Some(index), |line| {
                                        line.bg(rgb(0x265fa8)).text_color(rgb(0xffffff))
                                    })
                                    .on_click(move |_, window, cx| {
                                        let Some(owner) = owner.upgrade() else {
                                            return;
                                        };
                                        owner.update(cx, |view, cx| {
                                            if view.failure.failed() {
                                                return;
                                            }
                                            if let Some(focus) = &focus {
                                                window.focus(focus, cx);
                                            }
                                            let result = select(view, id, token, index, true);
                                            view.apply_result(result, window, cx);
                                        });
                                    })
                                    .into_any_element()
                            })
                            .collect();
                    }
                    Err(error) => {
                        failure.fail(error, cx);
                        window.defer(cx, |window, _| window.remove_window());
                    }
                }
            }
            range
                .map(|_| div().h(px(ROW_HEIGHT)).into_any_element())
                .collect()
        });
        let Some((nav, current, token)) = nav else {
            return div()
                .w_full()
                .flex_none()
                .children(header)
                .child(list.w_full().h(px(self.height)))
                .into_any_element();
        };
        let max = self.count.saturating_sub(1);
        let page = ((self.height / ROW_HEIGHT) as usize).max(1);
        let scroll = nav.scroll.clone();
        div()
            .id(("table-keys", slot))
            .track_focus(&nav.focus)
            .border_1()
            .border_color(transparent_black())
            .focus(|d| d.border_color(rgb(0x265fa8)))
            .on_key_down(cx.listener(move |view, event: &KeyDownEvent, window, cx| {
                if view.failure.failed()
                    || event.keystroke.modifiers.modified()
                    || event.prefer_character_input
                {
                    return;
                }
                let (target, activate) = match event.keystroke.key.as_str() {
                    "up" => (current.saturating_sub(1), false),
                    "down" => (current.saturating_add(1).min(max), false),
                    "home" => (0, false),
                    "end" => (max, false),
                    "pageup" => (current.saturating_sub(page), false),
                    "pagedown" => (current.saturating_add(page).min(max), false),
                    "enter" | "space" => (current, true),
                    _ => return,
                };
                window.prevent_default();
                cx.stop_propagation();
                if activate && event.is_held {
                    return;
                }
                scroll.scroll_to_item(target, ScrollStrategy::Nearest);
                if !activate && current == target {
                    cx.notify();
                    return;
                }
                let result = select(view, id, token, target, activate);
                view.apply_result(result, window, cx);
            }))
            .w_full()
            .flex_none()
            .children(header)
            .child(list.track_scroll(&nav.scroll).w_full().h(px(self.height)))
            .into_any_element()
    }
}

fn select(
    view: &mut View,
    id: usize,
    generation: u64,
    row: usize,
    activate: bool,
) -> Result<(), String> {
    let json: String = bridge()?
        .funcall(
            "dispatch_row_selection",
            (view.route, id, generation, row, activate),
        )
        .map_err(|e| e.to_string())?;
    apply_update(&mut view.root, &json)
}
