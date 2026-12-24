use super::*;

#[derive(Deserialize)]
pub(super) struct Tab {
    dock: usize,
    id: usize,
    pane: usize,
    index: usize,
    name: Option<String>,
    active: bool,
    style: Appearance,
}

#[derive(Clone)]
struct Drag {
    route: u64,
    dock: usize,
    name: String,
}

impl Render for Drag {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div().child(self.name.clone())
    }
}

fn transfer(drag: &Drag, pane: usize, index: usize) -> Result<Node, String> {
    let ruby = Ruby::get().map_err(|e| e.to_string())?;
    let module: magnus::RModule = ruby
        .class_object()
        .const_get("GPUI")
        .map_err(|e| e.to_string())?;
    let json: String = module
        .funcall(
            "dispatch_drop",
            (drag.route, drag.dock, drag.name.clone(), pane, index),
        )
        .map_err(|e| e.to_string())?;
    serde_json::from_str(&json).map_err(|e| e.to_string())
}

impl Tab {
    pub(super) fn element(&self, route: u64, cx: &Context<View>) -> AnyElement {
        let (dock, id, pane, index) = (self.dock, self.id, self.pane, self.index);
        let target = self
            .style
            .apply(div())
            .id(("dock-tab", id))
            .when(self.active, |el| el.font_weight(FontWeight::BOLD))
            .on_drop(cx.listener(move |view, drag: &Drag, window, cx| {
                if !view.failure.failed() && drag.dock == dock && drag.route == view.route {
                    let result = transfer(drag, pane, index).map(|root| view.root = root);
                    view.apply_result(result, window, cx);
                }
            }));
        if let Some(name) = self.name.clone() {
            target
                .child(name.clone())
                .cursor_pointer()
                .focusable()
                .tab_stop(true)
                .role(Role::Button)
                .aria_label(name.clone())
                .on_click(cx.listener(move |view, _, window, cx| view.activate(id, window, cx)))
                .on_drag(Drag { route, dock, name }, |drag, _, _, cx| {
                    cx.new(|_| drag.clone())
                })
                .into_any_element()
        } else {
            target.child("Drop here").into_any_element()
        }
    }
}
