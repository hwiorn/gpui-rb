use super::*;
use std::{cell::Cell, ops::Range, rc::Rc};

#[derive(Clone, Copy, Deserialize, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Alignment {
    Top,
    Bottom,
}

#[derive(Clone, Copy, Deserialize)]
struct Options {
    // id addresses the Ruby reader in this frame. owner follows the mounted
    // viewport across insertions and removals, independently of reader order.
    id: usize,
    owner: usize,
    generation: u64,
    count: usize,
    height: u16,
    width: Option<u16>,
    row_height: Option<uniform::RowHeight>,
    alignment: Alignment,
    scroll_to: Option<usize>,
    #[serde(default)]
    scroll_revision: u64,
    on_scroll: bool,
}

#[derive(Deserialize)]
struct Wire {
    #[serde(flatten)]
    options: Options,
    #[serde(default)]
    sizing: list_state::Sizing,
    variable: Option<list_state::Config>,
    uniform: Option<uniform::Config>,
}

#[derive(Deserialize)]
#[serde(try_from = "Wire")]
pub(super) struct Items {
    options: Options,
    sizing: list_state::Sizing,
    variable: Option<list_state::Config>,
    uniform: Option<uniform::Config>,
}

impl TryFrom<Wire> for Items {
    type Error = &'static str;

    fn try_from(wire: Wire) -> Result<Self, Self::Error> {
        let options = wire.options;
        let uniform = options.row_height.is_some();
        // ListState keeps measurement metadata per row; UniformList only needs the count.
        let max_count = if uniform { 10_000_000 } else { 100_000 };
        let minimum = match options.row_height {
            Some(uniform::RowHeight::Fixed(height)) => u32::from(height.get()),
            _ => 8,
        };
        if options.count > max_count
            || options.width == Some(0)
            || !(1..=4096).contains(&options.height)
            || u32::from(options.height) > minimum * 512
            || options.scroll_to.is_some_and(|i| i >= options.count)
            || (uniform
                && (options.on_scroll
                    || options.alignment != Alignment::Top
                    || wire.variable.is_some()
                    || wire.sizing != list_state::Sizing::Auto))
        {
            return Err("invalid list viewport or range");
        }
        if let Some(config) = wire.uniform.as_ref() {
            if !uniform {
                return Err("uniform options require fixed-height rows");
            }
            config.validate(options.count, options.scroll_to)?;
        }
        if let Some(config) = wire.variable.as_ref() {
            config.validate(options.count)?;
        }
        Ok(Self {
            options,
            sizing: wire
                .variable
                .as_ref()
                .map_or(wire.sizing, |config| config.sizing),
            variable: wire.variable,
            uniform: wire.uniform,
        })
    }
}

struct Scroll<S> {
    handle: S,
    target: Cell<Option<(usize, u64)>>,
}

impl<S> Scroll<S> {
    fn new(handle: S) -> Rc<Self> {
        Rc::new(Self {
            handle,
            target: Cell::new(None),
        })
    }

    // Do not undo manual scrolling on a redraw with an unchanged target.
    fn changed(&self, target: Option<usize>, revision: u64) -> Option<usize> {
        let request = target.map(|index| (index, revision));
        let previous = self.target.replace(request);
        target.filter(|_| request != previous)
    }
}

impl Options {
    fn fetch(self, route: u64, range: &Range<usize>, fresh: bool) -> Result<Vec<Node>, String> {
        let payload: String = bridge()?
            .funcall(
                "dispatch_list_items",
                (
                    route,
                    self.id,
                    self.generation,
                    range.start,
                    range.end,
                    fresh,
                ),
            )
            .map_err(|e| e.to_string())?;
        let items: Vec<Node> =
            canvas_image::painting(|| serde_json::from_str(&payload)).map_err(|e| e.to_string())?;
        // A stale generation deliberately returns no items.
        if !items.is_empty() && items.len() != range.len() {
            return Err("unexpected list item count".into());
        }
        Ok(items)
    }

    fn row(self) -> Div {
        match self.row_height {
            Some(uniform::RowHeight::Fixed(height)) => div()
                .w_full()
                .h(px(f32::from(height.get())))
                .overflow_hidden(),
            // GPUI samples the intrinsic height of a single item before sizing
            // the visible range. Keep even an empty sample nonzero and bounded.
            Some(uniform::RowHeight::Auto) => div()
                .w_full()
                .min_h(px(f32::from(self.height.div_ceil(512))))
                .overflow_hidden(),
            None => div().w_full().min_h(px(8.)),
        }
    }

    fn uniform_scroll(
        self,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> UniformListScrollHandle {
        let state = window.use_keyed_state(("uniform-scroll", self.owner), cx, |_, _| {
            Scroll::new(UniformListScrollHandle::new())
        });
        let scroll = state.read(cx);
        if let Some(index) = scroll.changed(self.scroll_to, self.scroll_revision) {
            scroll
                .handle
                .scroll_to_item_strict(index, ScrollStrategy::Top);
        }
        scroll.handle.clone()
    }

    fn measured_scroll(self, window: &mut Window, cx: &mut Context<View>) -> ListState {
        let (key, alignment) = match self.alignment {
            Alignment::Top => ("list-top", ListAlignment::Top),
            Alignment::Bottom => ("list-bottom", ListAlignment::Bottom),
        };
        let state = window.use_keyed_state((key, self.owner), cx, |_, _| {
            // Scroll bounds use measured rows. Include a small buffer so an
            // exactly filled viewport can still reveal the next item.
            Scroll::new(ListState::new(self.count, alignment, px(96.)))
        });
        let scroll = state.read(cx).clone();
        if scroll.handle.item_count() != self.count {
            scroll.handle.reset(self.count);
            scroll.target.set(None);
        }
        if let Some(index) = scroll.changed(self.scroll_to, self.scroll_revision) {
            scroll.handle.scroll_to(ListOffset {
                item_ix: index,
                offset_in_item: px(0.),
            });
        }
        scroll.handle.clone()
    }

    fn attach_scroll(self, state: &ListState, cx: &mut Context<View>) {
        state.set_scroll_handler(
            cx.listener(move |view, event: &ListScrollEvent, window, cx| {
                if !self.on_scroll || view.failure.failed() {
                    return;
                }
                let first = event.visible_range.start.min(self.count);
                let limit = event.visible_range.end.min(self.count);
                let result = bridge().and_then(|module| {
                    let json: String = module
                        .funcall(
                            "dispatch_list_scroll",
                            (
                                view.route,
                                self.id,
                                self.generation,
                                first,
                                limit,
                                event.is_scrolled,
                                event.is_following_tail,
                            ),
                        )
                        .map_err(|e| e.to_string())?;
                    apply_update(&mut view.root, &json)
                });
                view.apply_result(result, window, cx);
            }),
        );
    }
}

impl Items {
    pub(super) fn element(
        &self,
        route: u64,
        failure: WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let mut options = self.options;
        if let Some(owner) = self.uniform.as_ref().and_then(|config| config.owner) {
            options.owner = owner;
        }
        let height = px(f32::from(options.height));
        let infer = self.sizing == list_state::Sizing::Infer
            || self.uniform.as_ref().is_some_and(uniform::Config::infer);
        let container = div().flex_none();
        let container = if infer {
            container.max_h(height)
        } else {
            container.h(height)
        };
        let container = match options.width {
            Some(width) => container.w(px(f32::from(width))),
            None => container.w_full(),
        };
        if options.count == 0 && self.variable.is_none() {
            return container.into_any_element();
        }
        let mounted = self.variable.as_ref().map(|config| {
            let binding = list_state::Binding {
                route,
                id: options.id,
                generation: options.generation,
                height: options.height,
            };
            let alignment = match options.alignment {
                Alignment::Top => ListAlignment::Top,
                Alignment::Bottom => ListAlignment::Bottom,
            };
            config.mount(binding, alignment, window, cx)
        });
        let observer = mounted
            .clone()
            .map(|control| control.observer(failure.clone()));

        // Measurement and paint can request the same item. Retire the previous
        // Ruby frame exactly once per draw, not once per measurement.
        let uniform_target = uniform::Target {
            route,
            id: options.id,
            generation: options.generation,
            failure: failure.clone(),
        };
        let fresh = Cell::new(true);
        let render = cx.processor(
            move |_, range: Range<usize>, window, cx| -> Vec<AnyElement> {
                if !failure.failed() {
                    match options.fetch(route, &range, fresh.replace(false)) {
                        Ok(items) if !items.is_empty() => {
                            return items
                                .into_iter()
                                .map(|item| {
                                    let child = item.element(route, &failure, window, cx);
                                    options.row().child(child).into_any_element()
                                })
                                .collect();
                        }
                        Ok(_) => {}
                        Err(error) => {
                            failure.fail(error, cx);
                            window.defer(cx, |window, _| window.remove_window());
                        }
                    }
                }
                // GPUI still requires a nonzero measurement while closing a failed window.
                range.map(|_| options.row().into_any_element()).collect()
            },
        );
        let viewport = if options.row_height.is_some() {
            let scroll = options.uniform_scroll(window, cx);
            let mut list = uniform_list(("uniform-list", options.owner), options.count, render)
                .track_scroll(&scroll)
                .w_full();
            if let Some(config) = &self.uniform {
                list = config.configure(list, scroll, uniform_target, window, cx);
            } else {
                // GPUI stores this flag on the retained scroll handle.
                list = list.y_flipped(false);
            }
            if infer {
                list.max_h(height).into_any_element()
            } else {
                list.h(height).into_any_element()
            }
        } else {
            let state = match mounted.as_ref() {
                Some(control) => control.state(options.scroll_to, options.scroll_revision),
                None => options.measured_scroll(window, cx),
            };
            options.attach_scroll(&state, cx);
            let list = list(state, move |index, window, cx| {
                let row = render(index..index + 1, window, cx)
                    .pop()
                    .unwrap_or_else(|| options.row().into_any_element());
                match &mounted {
                    Some(control) => control.row(index, row),
                    None => row,
                }
            })
            .w_full();
            if infer {
                list.with_sizing_behavior(ListSizingBehavior::Infer)
                    .max_h(height)
                    .into_any_element()
            } else {
                list.h(height).into_any_element()
            }
        };
        container
            .child(viewport)
            .children(observer)
            .into_any_element()
    }
}
