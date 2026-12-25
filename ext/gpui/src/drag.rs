use super::*;
use std::rc::Rc;

#[derive(Deserialize)]
#[serde(untagged)]
enum WirePreview {
    Label(String),
    Live {
        #[serde(rename = "live")]
        _live: Box<Node>,
    },
    Custom(Box<tooltip::Content>),
}

#[derive(Clone, Deserialize)]
#[serde(try_from = "WirePreview")]
struct Preview(Rc<WirePreview>);

impl TryFrom<WirePreview> for Preview {
    type Error = &'static str;

    fn try_from(value: WirePreview) -> Result<Self, Self::Error> {
        if let WirePreview::Label(label) = &value
            && (label.trim().is_empty()
                || label.len() > 256
                || label
                    .chars()
                    .any(|ch| ch.is_control() || matches!(ch, '\u{2028}' | '\u{2029}')))
        {
            return Err("invalid drag label");
        }
        Ok(Self(Rc::new(value)))
    }
}

#[derive(Clone)]
struct Payload {
    route: u64,
    owner: WeakEntity<View>,
    id: usize,
    preview: Option<Preview>,
}

impl Render for Payload {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let Some(preview) = &self.preview else {
            return div().size(px(12.)).rounded(px(4.)).bg(rgb(0x265fa8));
        };
        let frame = div()
            .max_w(px(320.))
            .max_h(px(160.))
            .overflow_hidden()
            .rounded(px(4.));
        match preview.0.as_ref() {
            WirePreview::Live { .. } => {
                if window.window_handle().window_id().as_u64() != self.route {
                    return div();
                }
                let Some(owner) = self.owner.upgrade() else {
                    return div();
                };
                owner.update(cx, |view, cx| {
                    if view.failure.failed() || view.route != self.route {
                        return div();
                    }
                    // Resolve the current frame, never the handlers captured at gesture start.
                    match drag_value::<Node>(self.route, "visual", self.id, None) {
                        Ok(Some(node)) => {
                            // Drawn outside the root that sets the default size.
                            frame.text_size(px(14.)).child(node.element(
                                view.route,
                                &view.failure,
                                window,
                                cx,
                            ))
                        }
                        Ok(None) => div(),
                        Err(error) => {
                            view.failure.fail(error, cx);
                            div()
                        }
                    }
                })
            }
            WirePreview::Label(text) => frame
                .bg(rgb(0x265fa8))
                .text_color(white())
                .p(px(8.))
                .truncate()
                .child(text.clone()),
            WirePreview::Custom(content) => frame
                .bg(white())
                .text_color(rgb(0x202124))
                .child(content.element()),
        }
    }
}

#[derive(Deserialize)]
pub(super) struct Source {
    preview: Option<Preview>,
    id: usize,
    #[serde(default)]
    external: bool,
    #[serde(default)]
    auxiliary: bool,
    child: Box<Node>,
}

fn drag_value<T: serde::de::DeserializeOwned>(
    route: u64,
    kind: &str,
    source: usize,
    target: Option<(u64, usize)>,
) -> Result<Option<T>, String> {
    let module = bridge()?;
    let json: String = match target {
        // The source can belong to another window.
        Some((from, target)) => {
            module.funcall("dispatch_drag", (route, kind, from, source, target))
        }
        None => module.funcall("dispatch_drag", (route, kind, source)),
    }
    .map_err(|e| e.to_string())?;
    serde_json::from_str(&json).map_err(|e| e.to_string())
}

fn highlight(style: &Appearance) -> StyleRefinement {
    let mut el = style.apply_layout(div());
    let details = &style.details;
    if style.border.is_none() && (style.border_width.is_some() || details.has_border_side()) {
        el = details.border_sides(el.border(px(details.border_width(style.border_width))));
    }
    el.style().clone()
}

#[derive(Deserialize)]
pub(super) struct Target {
    id: usize,
    #[serde(default)]
    auxiliary: bool,
    #[serde(default)]
    track_move: bool,
    #[serde(default)]
    dynamic_drag_over: bool,
    drag_over: Option<Appearance>,
    group: Option<String>,
    group_drag_over: Option<Appearance>,
    child: Box<Node>,
}

fn auxiliary(el: Stateful<Div>, source: bool, id: usize, cx: &Context<View>) -> Stateful<Div> {
    el.on_aux_click(cx.listener(move |view, event: &ClickEvent, window, cx| {
        let ClickEvent::Mouse(click) = event else {
            return;
        };
        if view.failure.failed() {
            return;
        }
        let button = match click.up.button {
            MouseButton::Left => return,
            MouseButton::Middle => "middle",
            MouseButton::Right => "right",
            MouseButton::Navigate(NavigationDirection::Back) => "back",
            MouseButton::Navigate(NavigationDirection::Forward) => "forward",
        };
        let result = bridge().and_then(|module| {
            let update: String = module
                .funcall(
                    "dispatch_drag",
                    (
                        view.route,
                        "aux",
                        source,
                        id,
                        button,
                        f64::from(f32::from(click.up.position.x)),
                        f64::from(f32::from(click.up.position.y)),
                        click.up.click_count,
                        interactive::flags(click.up.modifiers),
                    ),
                )
                .map_err(|e| e.to_string())?;
            apply_update(&mut view.root, &update)
        });
        view.apply_result(result, window, cx);
    }))
}

// Only ask Ruby for paths if the platform requests an external drag.
fn export(drag: &Payload) -> Result<Option<ExternalDragPayload>, String> {
    let json: String = bridge()?
        .funcall("dispatch_drag", (drag.route, "export", drag.id))
        .map_err(|e| e.to_string())?;
    let files: Option<Vec<(std::path::PathBuf, bool)>> =
        serde_json::from_str(&json).map_err(|e| e.to_string())?;
    Ok(files.map(|paths| ExternalDragPayload::Files(FileDragPaths::new(paths))))
}

#[derive(Deserialize)]
pub(super) struct Auxiliary {
    id: Option<usize>,
    child: Box<Node>,
}

impl Auxiliary {
    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let child = self.child.element(route, failure, window, cx);
        let Some(id) = self.id else { return child };
        auxiliary(div().id(("auxiliary", id)).child(child), false, id, cx).into_any_element()
    }
}

impl Source {
    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let id = self.id;
        let child = self.child.element(route, failure, window, cx);
        let errors = failure.clone();
        let group = failure.clone();
        div()
            .id(("drag-source", id))
            .child(child)
            .on_drag(
                Payload {
                    route,
                    id,
                    owner: cx.weak_entity(),
                    preview: self.preview.clone(),
                },
                move |drag, _, _, cx| {
                    group.drag.start(drag.route);
                    cx.new(|_| drag.clone())
                },
            )
            .when(self.external, |el| {
                el.external_drag_payload::<Payload>(move |drag, _, cx| {
                    if errors.failed() {
                        return None;
                    }
                    match export(drag) {
                        Ok(files) => files,
                        Err(message) => {
                            errors.fail(message, cx);
                            None
                        }
                    }
                })
            })
            .when(self.auxiliary, |el| auxiliary(el, true, id, cx))
            .into_any_element()
    }
}

impl Target {
    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let id = self.id;
        // Refine the styled box itself rather than painting behind its background.
        let layout = match self.child.as_ref() {
            Node::Column {
                style,
                gap,
                children,
            } => style
                .apply_layout(div().flex().flex_col().gap(px(*gap)))
                .children(
                    children
                        .iter()
                        .map(|child| child.element(route, failure, window, cx)),
                ),
            child => div().child(child.element(route, failure, window, cx)),
        };
        let errors = failure.clone();
        layout
            .id(("drop-target", id))
            .when(self.auxiliary, |el| auxiliary(el, false, id, cx))
            .when_some(self.drag_over.as_ref().map(highlight), |el, style| {
                el.drag_over::<Payload>(move |_, _, _, _| style.clone())
            })
            .when(self.dynamic_drag_over, |el| {
                let failure = failure.clone();
                el.drag_over::<Payload>(move |base, drag, _, cx| {
                    if failure.failed() {
                        return base;
                    }
                    match drag_value::<Appearance>(
                        route,
                        "highlight",
                        drag.id,
                        Some((drag.route, id)),
                    ) {
                        Ok(Some(style)) => highlight(&style),
                        Ok(None) => base,
                        Err(error) => {
                            failure.fail(error, cx);
                            base
                        }
                    }
                })
            })
            .when_some(
                self.group
                    .clone()
                    .zip(self.group_drag_over.as_ref().map(highlight)),
                |el, (group, style)| el.group_drag_over::<Payload>(group, |_| style),
            )
            .can_drop(move |item, _, cx| {
                let Some(drag) = item.downcast_ref::<Payload>() else {
                    return false;
                };
                if errors.failed() || errors.drag.covered(route) {
                    return false;
                }
                match bridge().and_then(|module| {
                    module
                        .funcall::<_, _, bool>(
                            "dispatch_drag",
                            (route, "permit", drag.route, drag.id, id),
                        )
                        .map_err(|e| e.to_string())
                }) {
                    Ok(allowed) => allowed,
                    Err(message) => {
                        errors.fail(message, cx);
                        false
                    }
                }
            })
            .when(self.track_move, |el| {
                el.on_drag_move::<Payload>(cx.listener(
                    move |view, event: &DragMoveEvent<Payload>, window, cx| {
                        let Some(drag) = event.dragged_item().downcast_ref::<Payload>() else {
                            return;
                        };
                        let covered = view.failure.drag.covered(view.route);
                        if view.failure.failed() || covered && !view.failure.drag.entered() {
                            return;
                        }
                        // Another window took the pointer: report once that it left.
                        let pos = if covered {
                            point(px(-1.), px(-1.))
                        } else {
                            event.event.position - event.bounds.origin
                        };
                        let size = event.bounds.size;
                        let bounds = vec![
                            f64::from(f32::from(pos.x)),
                            f64::from(f32::from(pos.y)),
                            f64::from(f32::from(size.width)),
                            f64::from(f32::from(size.height)),
                        ];
                        let result = bridge().and_then(|module| {
                            let json: String = module
                                .funcall(
                                    "dispatch_drag",
                                    (view.route, "move", drag.route, drag.id, id, bounds),
                                )
                                .map_err(|e| e.to_string())?;
                            apply_update(&mut view.root, &json)
                        });
                        view.apply_result(result, window, cx);
                    },
                ))
            })
            .on_drop(cx.listener(move |view, drag: &Payload, window, cx| {
                if view.failure.failed() {
                    return;
                }
                cx.stop_propagation();
                let result = transfer(drag, view.route, id, &mut view.root);
                view.apply_result(result, window, cx);
            }))
            .into_any_element()
    }
}

fn transfer(drag: &Payload, route: u64, target: usize, root: &mut Node) -> Result<(), String> {
    let json: String = bridge()?
        .funcall("dispatch_transfer", (drag.route, route, drag.id, target))
        .map_err(|e| e.to_string())?;
    apply_update(root, &json)
}
