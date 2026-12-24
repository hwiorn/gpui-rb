use super::*;
use serde::Serialize;
use std::{
    cell::{Cell, RefCell},
    num::NonZeroUsize,
    rc::Rc,
};

#[derive(Deserialize, Default, Clone, Copy, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Axis {
    #[default]
    Vertical,
    Horizontal,
    Both,
}

#[derive(Deserialize, Clone, Copy)]
#[serde(tag = "op", rename_all = "lowercase", deny_unknown_fields)]
enum Command {
    Offset { x: f64, y: f64 },
    Item { index: usize },
    Top { index: usize },
    Bottom,
    Anchor { id: usize },
}

#[derive(Deserialize)]
struct Tracking {
    owner: NonZeroUsize,
    revision: u64,
    command: Option<Command>,
}

#[derive(Deserialize)]
struct Wire {
    #[serde(default)]
    axis: Axis,
    #[serde(default)]
    restrict_scroll_to_axis: bool,
    tracking: Option<Tracking>,
    style: Appearance,
    gap: f32,
    id: usize,
    children: Vec<Node>,
}

#[derive(Deserialize)]
#[serde(try_from = "Wire")]
pub(super) struct Viewport(Wire);

impl TryFrom<Wire> for Viewport {
    type Error = &'static str;

    fn try_from(wire: Wire) -> Result<Self, Self::Error> {
        if !wire.gap.is_finite() || wire.gap < 0. {
            return Err("invalid scroll gap");
        }
        if let Some(tracking) = &wire.tracking {
            if wire.children.len() > 65_535 {
                return Err("too many tracked children");
            }
            if let Some(command) = tracking.command {
                let valid = match command {
                    Command::Offset { x, y } => {
                        x.abs() <= 16_777_216.
                            && y.abs() <= 16_777_216.
                            && (wire.axis != Axis::Horizontal || y == 0.)
                            && (wire.axis != Axis::Vertical || x == 0.)
                    }
                    Command::Item { index } => index < wire.children.len(),
                    Command::Top { index } => {
                        wire.axis != Axis::Horizontal && index < wire.children.len()
                    }
                    Command::Bottom => wire.axis != Axis::Horizontal,
                    Command::Anchor { .. } => !wire.children.is_empty(),
                };
                if !valid || tracking.revision == 0 {
                    return Err("invalid scroll command");
                }
            }
        }
        Ok(Self(wire))
    }
}

#[derive(Serialize, PartialEq)]
struct Geometry {
    #[serde(skip)]
    revision: u64,
    offset: [f32; 2],
    max_offset: [f32; 2],
    bounds: [f32; 4],
    logical_scroll_top: (usize, f32),
    logical_scroll_bottom: (usize, f32),
    items: Vec<[f32; 4]>,
}

fn rect(bounds: Bounds<Pixels>) -> [f32; 4] {
    [
        bounds.origin.x.into(),
        bounds.origin.y.into(),
        bounds.size.width.into(),
        bounds.size.height.into(),
    ]
}

impl Geometry {
    fn read(handle: &ScrollHandle, revision: u64) -> Result<Self, String> {
        let offset = handle.offset();
        let limit = handle.max_offset();
        let (top, top_offset) = handle.logical_scroll_top();
        let (bottom, bottom_offset) = handle.logical_scroll_bottom();
        let items = (0..handle.children_count())
            .map(|index| handle.bounds_for_item(index).map(rect))
            .collect::<Option<Vec<_>>>()
            .ok_or("inconsistent GPUI scroll measurements")?;
        Ok(Self {
            revision,
            offset: [offset.x.into(), offset.y.into()],
            max_offset: [limit.x.into(), limit.y.into()],
            bounds: rect(handle.bounds()),
            logical_scroll_top: (top, top_offset.into()),
            logical_scroll_bottom: (bottom, bottom_offset.into()),
            items,
        })
    }
}

#[derive(Default)]
struct Mounted {
    handle: ScrollHandle,
    revision: Cell<u64>,
    pending_anchor: Cell<Option<usize>>,
    previous: RefCell<Option<Geometry>>,
}

impl Mounted {
    // Both the viewport and its descendant markers are built under the same
    // window/view id. GPUI retires the keyed state if the mount disappears.
    fn get(owner: NonZeroUsize, window: &mut Window, cx: &mut Context<View>) -> Rc<Self> {
        let state = window.use_keyed_state(("scroll-state", owner.get()), cx, |_, _| {
            Rc::new(Self::default())
        });
        state.read(cx).clone()
    }

    fn apply(&self, tracking: &Tracking) {
        self.pending_anchor.set(None);
        let Some(command) = tracking.command else {
            return;
        };
        if self.revision.replace(tracking.revision) == tracking.revision {
            return;
        }
        match command {
            Command::Offset { x, y } => self.handle.set_offset(point(px(x as f32), px(y as f32))),
            Command::Item { index } => self.handle.scroll_to_item(index),
            Command::Top { index } => self.handle.scroll_to_top_of_item(index),
            Command::Bottom => self.handle.scroll_to_bottom(),
            Command::Anchor { id } => self.pending_anchor.set(Some(id)),
        }
    }

    fn measure(&self, revision: u64) -> Option<Result<String, String>> {
        let geometry = match Geometry::read(&self.handle, revision) {
            Ok(geometry) => geometry,
            Err(error) => return Some(Err(error)),
        };
        if self.previous.borrow().as_ref() == Some(&geometry) {
            return None;
        }
        let json = serde_json::to_string(&geometry).map_err(|e| e.to_string());
        self.previous.replace(Some(geometry));
        Some(json)
    }
}

impl Tracking {
    fn frame(&self, frame: Div, window: &mut Window, cx: &mut Context<View>) -> Stateful<Div> {
        let owner = self.owner.get();
        let revision = self.revision;
        let state = Mounted::get(self.owner, window, cx);
        state.apply(self);
        let handle = state.handle.clone();
        let publish = Rc::new(cx.listener(
            move |view, message: &Result<String, String>, window, cx| {
                if view.failure.failed() {
                    return;
                }
                let result = match message {
                    Ok(json) => bridge().and_then(|module| {
                        module
                            .funcall::<_, _, Option<String>>(
                                "dispatch_scroll_snapshot",
                                (view.route, owner, revision, json.as_str()),
                            )
                            .map_err(|e| e.to_string())
                    }),
                    Err(error) => Err(error.clone()),
                };
                interactive::finish(result, view, window, cx);
            },
        ));
        frame
            .on_children_prepainted(move |_, window, cx| {
                // A tracked div fills its ScrollHandle instead of the callback's
                // bounds vector. Do not call Ruby during layout or paint.
                if let Some(message) = state.measure(revision) {
                    let publish = publish.clone();
                    window.defer(cx, move |window, cx| publish(&message, window, cx));
                }
            })
            .id(("tracked-scroll", owner))
            .track_scroll(&handle)
    }
}

impl Viewport {
    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let wire = &self.0;
        let frame = wire.style.apply(div().flex_none());
        let frame = if let Some(tracking) = &wire.tracking {
            // The original untracked viewport has one content wrapper. A
            // tracked viewport instead needs one child per logical item.
            let frame = wire.style.details.gaps(frame.flex().gap(px(wire.gap)));
            let layout = match wire.axis {
                Axis::Vertical => frame.flex_col(),
                Axis::Horizontal => frame.flex_row(),
                Axis::Both => frame.flex_col().items_start(),
            };
            tracking
                .frame(layout, window, cx)
                .children(wire.children.iter().map(|node| {
                    div()
                        .flex_none()
                        .child(node.element(route, failure, window, cx))
                }))
        } else {
            let content = wire.style.details.gaps(div().flex().gap(px(wire.gap)));
            let content = match wire.axis {
                Axis::Vertical => content.flex_col(),
                Axis::Horizontal => content.flex_row().flex_none().min_w_full(),
                Axis::Both => content.flex_col().flex_none().min_w_full(),
            };
            frame.id(("scroll", wire.id)).child(
                content.children(
                    wire.children
                        .iter()
                        .map(|node| node.element(route, failure, window, cx)),
                ),
            )
        };
        match wire.axis {
            Axis::Vertical => frame.overflow_y_scroll(),
            Axis::Horizontal => frame.overflow_x_scroll(),
            Axis::Both => frame.overflow_scroll(),
        }
        .when(wire.restrict_scroll_to_axis, |el| {
            el.restrict_scroll_to_axis()
        })
        .into_any_element()
    }
}

#[derive(Deserialize)]
pub(super) struct Marker {
    owner: NonZeroUsize,
    id: usize,
    children: Vec<Node>,
}

impl Marker {
    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let state = Mounted::get(self.owner, window, cx);
        let anchor = ScrollAnchor::for_handle(state.handle.clone());
        if state.pending_anchor.get() == Some(self.id) {
            state.pending_anchor.set(None);
            anchor.scroll_to(window, cx);
            window.request_animation_frame();
        }
        div()
            .flex()
            .flex_col()
            .flex_none()
            .id(("scroll-anchor", self.id))
            .anchor_scroll(Some(anchor))
            .children(
                self.children
                    .iter()
                    .map(|node| node.element(route, failure, window, cx)),
            )
            .into_any_element()
    }
}
