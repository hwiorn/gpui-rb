use super::{Node, View, WindowGroup, bridge, canvas_image, tooltip::Content};
use gpui::{
    AnyElement, App, Bounds, Context, ListHorizontalSizingBehavior, ListSizingBehavior, Pixels,
    Point, ScrollStrategy, UniformList, UniformListDecoration, UniformListScrollHandle, Window,
    div, prelude::*,
};
use magnus::prelude::*;
use serde::{Deserialize, Serialize};
use std::{
    cell::Cell,
    num::{NonZeroU16, NonZeroU64},
    ops::Range,
    rc::Rc,
};

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum RowHeight {
    Auto,
    #[serde(untagged)]
    Fixed(NonZeroU16),
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Sizing {
    Auto,
    Infer,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Horizontal {
    FitList,
    Unconstrained,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Strategy {
    Top,
    Center,
    Bottom,
    Nearest,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase", deny_unknown_fields)]
enum Command {
    Item {
        index: usize,
        strategy: Strategy,
        strict: bool,
        offset: usize,
        revision: NonZeroU64,
    },
    Bottom {
        revision: NonZeroU64,
    },
}

impl Command {
    fn revision(self) -> u64 {
        let (Self::Item { revision, .. } | Self::Bottom { revision }) = self;
        revision.get()
    }

    fn apply(self, scroll: &UniformListScrollHandle) {
        match self {
            // In GPUI 0.3.0 scroll_to_bottom uses usize::MAX; flipped prepaint
            // adds one to the index. Target the actual last visual item instead.
            Self::Bottom { .. } if scroll.y_flipped() => {
                scroll.scroll_to_item(0, ScrollStrategy::Bottom)
            }
            Self::Bottom { .. } => scroll.scroll_to_bottom(),
            Self::Item {
                index,
                strategy,
                offset,
                strict,
                ..
            } => {
                let strategy = match strategy {
                    Strategy::Top => ScrollStrategy::Top,
                    Strategy::Center => ScrollStrategy::Center,
                    Strategy::Bottom => ScrollStrategy::Bottom,
                    Strategy::Nearest => ScrollStrategy::Nearest,
                };
                match (strict, offset) {
                    (true, 0) => scroll.scroll_to_item_strict(index, strategy),
                    (false, 0) => scroll.scroll_to_item(index, strategy),
                    (true, _) => scroll.scroll_to_item_strict_with_offset(index, strategy, offset),
                    (false, _) => scroll.scroll_to_item_with_offset(index, strategy, offset),
                }
            }
        }
    }
}

#[derive(Clone, Copy, PartialEq, Serialize)]
struct Measurement {
    first: usize,
    limit: usize,
    count: usize,
    width: f64,
    height: f64,
    row_height: f64,
    offset_x: f64,
    offset_y: f64,
    content_width: f64,
    content_height: f64,
    y_flipped: bool,
    scrollable: bool,
    scrolled_to_end: Option<bool>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Config {
    sizing: Sizing,
    horizontal_sizing: Horizontal,
    width_from_item: Option<usize>,
    y_flipped: bool,
    pub(super) owner: Option<usize>,
    command: Option<Command>,
    #[serde(default)]
    decoration: bool,
}

#[derive(Clone)]
pub(super) struct Target {
    pub(super) route: u64,
    pub(super) id: usize,
    pub(super) generation: u64,
    pub(super) failure: WindowGroup,
}

impl Config {
    pub(super) fn validate(
        &self,
        count: usize,
        scroll_to: Option<usize>,
    ) -> Result<(), &'static str> {
        if self.width_from_item.is_some_and(|i| i >= count)
            || (self.command.is_some() && scroll_to.is_some())
            || (self.owner.is_none() && (self.command.is_some() || self.decoration))
            || matches!(self.command, Some(Command::Item { index, offset, .. }) if index >= count || offset >= 512)
        {
            return Err("invalid uniform list options");
        }
        Ok(())
    }

    pub(super) fn infer(&self) -> bool {
        matches!(self.sizing, Sizing::Infer)
    }

    pub(super) fn configure(
        &self,
        list: UniformList,
        scroll: UniformListScrollHandle,
        target: Target,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> UniformList {
        let list = list
            .with_width_from_item(self.width_from_item)
            .with_sizing_behavior(match self.sizing {
                Sizing::Infer => ListSizingBehavior::Infer,
                Sizing::Auto => ListSizingBehavior::Auto,
            })
            .with_horizontal_sizing_behavior(match self.horizontal_sizing {
                Horizontal::FitList => ListHorizontalSizingBehavior::FitList,
                Horizontal::Unconstrained => ListHorizontalSizingBehavior::Unconstrained,
            })
            .y_flipped(self.y_flipped);
        let Some(owner) = self.owner else {
            return list;
        };
        let state = window.use_keyed_state(("uniform-observer", owner), cx, |_, _| {
            Rc::new(Progress::default())
        });
        let progress = state.read(cx).clone();
        if let Some(command) = self.command
            && command.revision() > progress.revision.get()
        {
            command.apply(&scroll);
            progress.revision.set(command.revision());
        }
        let route = target.route;
        let failure = target.failure.clone();
        let render = cx
            .processor(move |_, node: Node, window, cx| node.element(route, &failure, window, cx));
        list.with_decoration(Observer {
            target,
            render: Box::new(render),
            owner,
            scroll,
            progress,
            decoration: self.decoration,
        })
    }
}

#[derive(Default)]
struct Progress {
    revision: Cell<u64>,
    reported: Cell<Option<(u64, Measurement)>>,
}

type RenderLayer = Box<dyn Fn(Node, &mut Window, &mut App) -> AnyElement>;

#[derive(Deserialize)]
#[serde(untagged)]
enum Layer {
    Interactive { live: Box<Node> },
    Passive(Box<Content>),
}

struct Observer {
    target: Target,
    render: RenderLayer,
    owner: usize,
    scroll: UniformListScrollHandle,
    progress: Rc<Progress>,
    decoration: bool,
}

impl Observer {
    fn overlays(&self, measurement: &Measurement) -> Result<Vec<Layer>, String> {
        if !self.decoration {
            return Ok(Vec::new());
        }
        let geometry = serde_json::to_string(measurement).map_err(|e| e.to_string())?;
        let reply: Option<String> = bridge()?
            .funcall(
                "dispatch_uniform_decoration",
                (
                    self.target.route,
                    self.target.id,
                    self.target.generation,
                    self.owner,
                    geometry,
                ),
            )
            .map_err(|e| e.to_string())?;
        let Some(json) = reply else {
            // A retired generation no longer owns this list.
            return Ok(Vec::new());
        };
        if json.len() > 1_048_576 {
            return Err("uniform overlay exceeds 1 MiB".into());
        }
        // Preserve the single-element wire format for existing decorations.
        if json.starts_with('[') {
            canvas_image::painting(|| serde_json::from_str(&json)).map_err(|e| e.to_string())
        } else {
            canvas_image::painting(|| serde_json::from_str(&json))
                .map(|node| vec![node])
                .map_err(|e| e.to_string())
        }
    }
}

impl UniformListDecoration for Observer {
    fn compute(
        &self,
        visible: Range<usize>,
        bounds: Bounds<Pixels>,
        offset: Point<Pixels>,
        item_height: Pixels,
        count: usize,
        window: &mut Window,
        cx: &mut App,
    ) -> AnyElement {
        let Some(size) = self.scroll.0.borrow().last_item_size else {
            return div().into_any_element();
        };
        if self.target.failure.failed()
            || visible.is_empty()
            || bounds.size.width <= gpui::px(0.)
            || bounds.size.height <= gpui::px(0.)
        {
            return div().into_any_element();
        }
        let y_flipped = self.scroll.y_flipped();
        let (first, limit) = if y_flipped {
            (count - visible.end, count - visible.start)
        } else {
            (visible.start, visible.end)
        };
        let measurement = Measurement {
            first,
            limit,
            count,
            width: bounds.size.width.to_f64(),
            height: bounds.size.height.to_f64(),
            row_height: item_height.to_f64(),
            offset_x: offset.x.to_f64(),
            offset_y: offset.y.to_f64(),
            content_width: size.contents.width.to_f64(),
            content_height: size.contents.height.to_f64(),
            y_flipped,
            scrollable: self.scroll.is_scrollable(),
            scrolled_to_end: self.scroll.is_scrolled_to_end(),
        };
        // GPUI computes decorations during prepaint, after laying out the visible rows.
        // Return all layers now so their geometry and hitboxes share the rows' frame.
        let overlays = match self.overlays(&measurement) {
            Ok(content) => content,
            Err(message) => {
                self.target.failure.fail(message, cx);
                window.defer(cx, |window, _| window.remove_window());
                return div().into_any_element();
            }
        };
        let key = (self.target.generation, measurement);
        if self.progress.reported.replace(Some(key)) != Some(key) {
            let target = self.target.clone();
            let owner = self.owner;
            let revision = self.progress.revision.get();
            // Only observation publication can write reactive state. Defer it until after paint.
            window.defer(cx, move |_, cx| {
                if target.failure.failed() {
                    return;
                }
                let result = serde_json::to_string(&measurement)
                    .map_err(|e| e.to_string())
                    .and_then(|json| {
                        bridge()?
                            .funcall::<_, _, bool>(
                                "dispatch_uniform_snapshot",
                                (
                                    target.route,
                                    target.id,
                                    target.generation,
                                    owner,
                                    revision,
                                    json,
                                ),
                            )
                            .map_err(|e| e.to_string())
                    });
                match result {
                    Ok(true) => target.failure.wake(cx),
                    Ok(false) => {}
                    Err(error) => target.failure.fail(error, cx),
                }
            });
        }
        // The root is prepainted at the scrolled content origin. Offset its child
        // (not the layout root) so that the decoration uses viewport coordinates.
        if overlays.is_empty() {
            return div().into_any_element();
        }
        div()
            .relative()
            .size_full()
            .children(overlays.into_iter().map(|layer| {
                let overlay = div().absolute().left(-offset.x).top(-offset.y);
                match layer {
                    // Only the live content's bounds intercept clicks. Keep the
                    // rest of the list interactive and allow wheel scrolling.
                    Layer::Interactive { live } => overlay
                        .max_w(bounds.size.width)
                        .max_h(bounds.size.height)
                        .block_mouse_except_scroll()
                        .child((self.render)(*live, window, cx)),
                    Layer::Passive(content) => overlay
                        .w(bounds.size.width)
                        .h(bounds.size.height)
                        .child(content.element()),
                }
            }))
            .into_any_element()
    }
}
