use super::*;
#[path = "divider.rs"]
mod divider;
use divider::Anchor;

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Axis {
    Horizontal,
    Vertical,
}

#[derive(Deserialize)]
pub(super) struct Split {
    id: usize,
    axis: Axis,
    width: f32,
    height: f32,
    position: i32,
    min_pane: i32,
    divider: i32,
    children: Box<[Node; 2]>,
}

#[derive(Clone, PartialEq)]
struct Handle {
    route: u64,
    id: usize,
    anchor: Entity<Option<Anchor>>,
}
impl Render for Handle {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div()
    }
}

impl Split {
    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        // A remounted divider has a new entity even when its Ruby state is reused.
        let anchor = window.use_keyed_state(("split-grab", self.id), cx, |_, _| None);
        let drag = Handle {
            route,
            id: self.id,
            anchor: anchor.clone(),
        };
        let key = drag.clone();
        let horizontal = matches!(self.axis, Axis::Horizontal);
        let position = self.position;
        let min = self.min_pane;
        let max = (if horizontal { self.width } else { self.height }) as i32 - self.divider - min;
        let frame = div()
            .flex_none()
            .flex()
            .w(px(self.width))
            .h(px(self.height));
        let leading = div().flex_none().overflow_hidden();
        let handle = div()
            .id(("split", self.id))
            .on_mouse_down(MouseButton::Left, move |event, _, cx| {
                let pointer = if horizontal {
                    event.position.x
                } else {
                    event.position.y
                };
                anchor.update(cx, |press, _| {
                    *press = Some(Anchor::new(position, pointer.into()))
                });
            })
            .flex_none()
            .bg(rgb(0xb8bec6))
            .hover(|s| s.bg(rgb(0x265fa8)));
        let size = px(position as f32);
        let thickness = px(self.divider as f32);
        let (frame, leading, handle) = if horizontal {
            (
                frame.flex_row(),
                leading.w(size).h_full(),
                handle.w(thickness).h_full().cursor_col_resize(),
            )
        } else {
            (
                frame.flex_col(),
                leading.h(size).w_full(),
                handle.h(thickness).w_full().cursor_row_resize(),
            )
        };
        frame
            .on_drag_move(
                cx.listener(move |view, event: &DragMoveEvent<Handle>, window, cx| {
                    if *event.drag(cx) != key || view.route != key.route || view.failure.failed() {
                        return;
                    }
                    let Some(press) = *key.anchor.read(cx) else {
                        return;
                    };
                    let pointer = if horizontal {
                        event.event.position.x
                    } else {
                        event.event.position.y
                    };
                    let next = press.position(pointer.into(), min, max);
                    if next == position {
                        return;
                    }
                    let result = resize(view, key.id, next);
                    view.apply_result(result, window, cx);
                }),
            )
            .child(leading.child(self.children[0].element(route, failure, window, cx)))
            .child(handle.on_drag(drag, |info, _, _, cx| cx.new(|_| info.clone())))
            .child(
                div()
                    .flex_1()
                    .overflow_hidden()
                    .child(self.children[1].element(route, failure, window, cx)),
            )
            .into_any_element()
    }
}

fn resize(view: &mut View, id: usize, position: i32) -> Result<(), String> {
    let json: String = bridge()?
        .funcall("dispatch_resize", (view.route, id, position))
        .map_err(|e| e.to_string())?;
    apply_update(&mut view.root, &json)
}
