use super::*;
use std::{
    cell::{Cell, RefCell},
    collections::{BTreeMap, BTreeSet},
    rc::Rc,
};

#[derive(Clone, Copy, Default, Deserialize, PartialEq)]
#[serde(rename_all = "lowercase")]
pub(super) enum Sizing {
    #[default]
    Auto,
    Infer,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Follow {
    Normal,
    Tail,
}

impl From<Follow> for FollowMode {
    fn from(value: Follow) -> Self {
        match value {
            Follow::Normal => Self::Normal,
            Follow::Tail => Self::Tail,
        }
    }
}

#[derive(Deserialize)]
pub(super) struct Config {
    slot: usize,
    base_count: usize,
    ack: u64,
    overdraw: u16,
    observe: Vec<usize>,
    #[serde(default)]
    initial_focus: Vec<(usize, FocusSpec)>,
    readiness: bool,
    measure_all: bool,
    hint: Option<f32>,
    follow: Follow,
    commands: Vec<Command>,
    pub(super) sizing: Sizing,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(untagged)]
enum FocusSpec {
    Flag(bool),
    Named(u64),
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
enum Command {
    MeasureAll,
    WithUniformItemHeight {
        height: f32,
    },
    Reset {
        count: usize,
    },
    ResetWithUniformHeight {
        count: usize,
        height: f32,
    },
    Remeasure,
    RemeasureItems {
        first: usize,
        limit: usize,
    },
    Splice {
        first: usize,
        limit: usize,
        insert: usize,
        count: usize,
    },
    SpliceFocusable {
        first: usize,
        limit: usize,
        focusable: Vec<FocusSpec>,
        count: usize,
    },
    Focus {
        index: usize,
        token: u64,
    },
    ScrollBy {
        distance: f32,
    },
    ScrollTo {
        index: usize,
        offset: f32,
    },
    ScrollToRevealItem {
        index: usize,
    },
    ScrollToEnd,
    SetFollowMode {
        mode: Follow,
    },
    PauseFollowingTail,
    ScrollbarDragStarted,
    ScrollbarDragEnded,
    SetOffsetFromScrollbar {
        x: f32,
        y: f32,
    },
}

fn valid_pixels(value: f32) -> bool {
    value.abs() <= 16_777_216.
}

fn valid_hint(value: f32) -> bool {
    value >= 1. && valid_pixels(value)
}

fn shift_rows<T>(
    rows: &mut BTreeMap<usize, T>,
    first: usize,
    limit: usize,
    insert: usize,
) -> BTreeMap<usize, T> {
    let rest = rows.split_off(&limit);
    let removed = rows.split_off(&first);
    rows.extend(
        rest.into_iter()
            .map(|(index, handle)| (index - (limit - first) + insert, handle)),
    );
    removed
}

fn unique_handles(rows: &BTreeMap<usize, u64>) -> bool {
    let mut tokens = BTreeSet::new();
    rows.values()
        .all(|&token| token != 0 && tokens.insert(token))
}

impl Config {
    pub(super) fn validate(&self, expected: usize) -> Result<(), &'static str> {
        use Command::*;
        let mut count = self.base_count;
        if self.overdraw > 2048
            || self.commands.len() > 1024
            || self.ack.checked_add(self.commands.len() as u64).is_none()
            || self.observe.len() > expected
            || self.observe.iter().any(|&i| i >= expected)
            || self.hint.is_some_and(|h| !valid_hint(h))
            || count > 100_000
            || self.initial_focus.len() > count
        {
            return Err("invalid list state");
        }
        let mut occupied = BTreeSet::new();
        let mut named = BTreeMap::new();
        for &(index, spec) in &self.initial_focus {
            if index >= count || !occupied.insert(index) || matches!(spec, FocusSpec::Flag(false)) {
                return Err("invalid focus row");
            }
            if let FocusSpec::Named(token) = spec {
                named.insert(index, token);
            }
        }
        if !unique_handles(&named) {
            return Err("invalid list focus handle");
        }
        for command in &self.commands {
            let valid = match command {
                MeasureAll => true,
                WithUniformItemHeight { height } => valid_hint(*height),
                Reset { count: next } => {
                    count = *next;
                    named.clear();
                    true
                }
                ResetWithUniformHeight {
                    count: next,
                    height,
                } => {
                    count = *next;
                    named.clear();
                    valid_hint(*height)
                }
                RemeasureItems { first, limit } => first <= limit && *limit <= count,
                Splice {
                    first,
                    limit,
                    insert,
                    count: next,
                } => {
                    let ok = first <= limit
                        && *limit <= count
                        && *insert <= 100_000
                        && count - (limit - first) + insert == *next;
                    if ok {
                        shift_rows(&mut named, *first, *limit, *insert);
                    }
                    count = *next;
                    ok
                }
                SpliceFocusable {
                    first,
                    limit,
                    focusable,
                    count: next,
                } => {
                    let ok = first <= limit
                        && *limit <= count
                        && focusable.len() <= 100_000
                        && count - (limit - first) + focusable.len() == *next;
                    if ok {
                        shift_rows(&mut named, *first, *limit, focusable.len());
                        for (offset, &spec) in focusable.iter().enumerate() {
                            if let FocusSpec::Named(token) = spec {
                                named.insert(first + offset, token);
                            }
                        }
                    }
                    count = *next;
                    ok && unique_handles(&named)
                }
                Focus { index, token } => named.get(index) == Some(token),
                ScrollBy { distance } => valid_pixels(*distance),
                ScrollTo { index, offset } => {
                    *index < count && *offset >= 0. && valid_pixels(*offset)
                }
                ScrollToRevealItem { index } => *index < count,
                SetOffsetFromScrollbar { x, y } => valid_pixels(*x) && valid_pixels(*y),
                Remeasure
                | ScrollToEnd
                | SetFollowMode { .. }
                | PauseFollowingTail
                | ScrollbarDragStarted
                | ScrollbarDragEnded => true,
            };
            if !valid || count > 100_000 {
                return Err("invalid list state command");
            }
        }
        if count != expected {
            return Err("list count does not match pending commands");
        }
        Ok(())
    }

    pub(super) fn mount(
        &self,
        binding: Binding,
        alignment: ListAlignment,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> Mounted {
        let entity = window.use_keyed_state(("list-state", self.slot), cx, |_, cx| {
            let state = ListState::new(self.base_count, alignment, px(self.overdraw.into()));
            let mut focus = BTreeMap::new();
            if !self.initial_focus.is_empty() {
                for &(index, spec) in &self.initial_focus {
                    focus.insert(
                        index,
                        RowFocus {
                            token: spec.token(),
                            handle: cx.focus_handle(),
                        },
                    );
                }
                state.splice_focusable(
                    0..self.base_count,
                    (0..self.base_count)
                        .map(|index| focus.get(&index).map(|row| row.handle.clone())),
                );
            }
            let state = if self.measure_all {
                state.measure_all()
            } else {
                state
            };
            let state = match self.hint {
                Some(h) => state.with_uniform_item_height(px(h)),
                None => state,
            };
            state.set_follow_mode(self.follow.into());
            Rc::new(Runtime {
                state,
                sequence: Cell::new(self.ack),
                target: Cell::new(None),
                focus: RefCell::new(focus),
            })
        });
        let runtime = entity.read(cx).clone();
        let mut reusable = BTreeMap::new();
        for (i, command) in self.commands.iter().enumerate() {
            let next = self.ack + i as u64 + 1;
            if next > runtime.sequence.get() {
                runtime.apply(command, window, cx, &mut reusable);
                runtime.sequence.set(next);
            }
        }
        let pending_error = Rc::new(RefCell::new(None));
        let error = pending_error.clone();
        let readiness = self.readiness;
        let observations = Rc::new(RefCell::new(BTreeSet::new()));
        let temporary = observations.clone();
        let eager = self.measure_all
            || self
                .commands
                .iter()
                .any(|c| matches!(c, Command::MeasureAll));
        let count = runtime.state.item_count();
        // In GPUI 0.3 layout_all_items visits readiness in 0..count order
        // (including already measured items), then renders the viewport again.
        // GPUI also lays out the prefix hidden by a large in-item offset.
        // Do not discard any rows that could belong to that viewport pass.
        let offset = f32::from(runtime.state.logical_scroll_top().offset_in_item).ceil() as usize;
        let pixels = usize::from(binding.height) + 2 * usize::from(self.overdraw) + offset;
        let budget = (pixels.div_ceil(8) + 4).max(32);
        let next = Cell::new(0);
        runtime
            .state
            .set_item_measurement_readiness(move |index, _| {
                if error.borrow().is_some() {
                    return false;
                }
                let ready = !readiness
                    || match binding.ready(index) {
                        Ok(ready) => ready,
                        Err(reason) => {
                            *error.borrow_mut() = Some(reason);
                            return false;
                        }
                    };
                if eager && count > budget && (index == 0 || next.get() == index) {
                    let seen = index + 1;
                    next.set(seen);
                    if seen > budget
                        && (seen == count || seen.is_multiple_of(budget))
                        && !temporary.borrow().is_empty()
                    {
                        if let Err(reason) = binding.checkpoint() {
                            *error.borrow_mut() = Some(reason);
                            return false;
                        }
                        temporary.borrow_mut().clear();
                    }
                } else {
                    next.set(usize::MAX);
                }
                ready
            });
        Mounted {
            runtime,
            binding,
            slot: self.slot,
            pending_error,
            observations,
            requested: Rc::new(self.observe.clone()),
        }
    }
}

impl FocusSpec {
    fn token(self) -> Option<u64> {
        match self {
            Self::Flag(_) => None,
            Self::Named(token) => Some(token),
        }
    }
}

struct RowFocus {
    token: Option<u64>,
    handle: FocusHandle,
}

struct Runtime {
    state: ListState,
    sequence: Cell<u64>,
    target: Cell<Option<(usize, u64)>>,
    focus: RefCell<BTreeMap<usize, RowFocus>>,
}

impl Runtime {
    fn apply(
        &self,
        command: &Command,
        window: &mut Window,
        cx: &mut App,
        reusable: &mut BTreeMap<u64, FocusHandle>,
    ) {
        use Command::*;
        let state = &self.state;
        // Retain detached named handles only until this command batch ends.
        // A move within or across splices must preserve GPUI's FocusId.
        let mut release = |first, limit, insert| {
            for row in shift_rows(&mut self.focus.borrow_mut(), first, limit, insert).into_values()
            {
                if let Some(token) = row.token {
                    reusable.insert(token, row.handle);
                }
            }
        };
        match command {
            MeasureAll => {
                state.clone().measure_all();
            }
            WithUniformItemHeight { height } => {
                state.clone().with_uniform_item_height(px(*height));
            }
            Reset { count } => {
                self.focus.borrow_mut().clear();
                state.reset(*count);
            }
            ResetWithUniformHeight { count, height } => {
                self.focus.borrow_mut().clear();
                state.reset_with_uniform_height(*count, px(*height));
            }
            Remeasure => state.remeasure(),
            RemeasureItems { first, limit } => state.remeasure_items(*first..*limit),
            Splice {
                first,
                limit,
                insert,
                ..
            } => {
                release(*first, *limit, *insert);
                state.splice(*first..*limit, *insert);
            }
            SpliceFocusable {
                first,
                limit,
                focusable,
                ..
            } => {
                release(*first, *limit, focusable.len());
                let handles = focusable.iter().enumerate().map(|(offset, &spec)| {
                    if matches!(spec, FocusSpec::Flag(false)) {
                        return None;
                    }
                    let token = spec.token();
                    let handle = token
                        .and_then(|id| reusable.remove(&id))
                        .unwrap_or_else(|| cx.focus_handle());
                    self.focus.borrow_mut().insert(
                        first + offset,
                        RowFocus {
                            handle: handle.clone(),
                            token,
                        },
                    );
                    Some(handle)
                });
                state.splice_focusable(*first..*limit, handles);
            }
            Focus { index, token } => {
                if let Some(row) = self.focus.borrow().get(index)
                    && row.token == Some(*token)
                {
                    window.focus(&row.handle, cx);
                }
            }
            ScrollBy { distance } => state.scroll_by(px(*distance)),
            ScrollTo { index, offset } => state.scroll_to(ListOffset {
                item_ix: *index,
                offset_in_item: px(*offset),
            }),
            ScrollToRevealItem { index } => state.scroll_to_reveal_item(*index),
            ScrollToEnd => state.scroll_to_end(),
            SetFollowMode { mode } => state.set_follow_mode((*mode).into()),
            PauseFollowingTail => state.pause_following_tail(),
            ScrollbarDragStarted => state.scrollbar_drag_started(),
            ScrollbarDragEnded => state.scrollbar_drag_ended(),
            SetOffsetFromScrollbar { x, y } => {
                state.set_offset_from_scrollbar(point(px(*x), px(*y)))
            }
        }
    }
}

#[derive(Clone, Copy)]
pub(super) struct Binding {
    pub(super) route: u64,
    pub(super) id: usize,
    pub(super) generation: u64,
    pub(super) height: u16,
}

impl Binding {
    fn checkpoint(self) -> Result<(), String> {
        bridge()?
            .funcall::<_, _, magnus::Value>(
                "dispatch_list_measurement_checkpoint",
                (self.route, self.id, self.generation),
            )
            .map(drop)
            .map_err(|error| error.to_string())
    }

    fn ready(self, index: usize) -> Result<bool, String> {
        bridge()?
            .funcall(
                "dispatch_list_ready",
                (self.route, self.id, self.generation, index),
            )
            .map_err(|error| error.to_string())
    }
}

#[derive(Clone)]
pub(super) struct Mounted {
    runtime: Rc<Runtime>,
    binding: Binding,
    slot: usize,
    pending_error: Rc<RefCell<Option<String>>>,
    observations: Rc<RefCell<BTreeSet<usize>>>,
    requested: Rc<Vec<usize>>,
}

fn rect(bounds: Bounds<Pixels>) -> [f32; 4] {
    [
        bounds.origin.x.into(),
        bounds.origin.y.into(),
        bounds.size.width.into(),
        bounds.size.height.into(),
    ]
}

fn xy(point: Point<Pixels>) -> [f32; 2] {
    [point.x.into(), point.y.into()]
}

impl Mounted {
    pub(super) fn state(&self, target: Option<usize>, revision: u64) -> ListState {
        let request = target.map(|index| (index, revision));
        if self.runtime.target.replace(request) != request
            && let Some(index) = target
        {
            self.runtime.state.scroll_to(ListOffset {
                item_ix: index,
                offset_in_item: px(0.),
            });
        }
        self.runtime.state.clone()
    }

    pub(super) fn row(&self, index: usize, row: AnyElement) -> AnyElement {
        self.observations.borrow_mut().insert(index);
        if let Some(focus) = self.runtime.focus.borrow().get(&index) {
            let id = match focus.token {
                Some(token) => format!("list-focus:{}:token:{}", self.slot, token),
                None => format!("list-focus:{}:{}", self.slot, index),
            };
            return div()
                .id(id)
                .track_focus(&focus.handle)
                .child(row)
                .into_any_element();
        }
        row
    }

    fn report(&self, window: &Window, cx: &App) -> Result<bool, String> {
        if let Some(error) = self.pending_error.borrow_mut().take() {
            return Err(error);
        }
        let state = &self.runtime.state;
        let top = state.logical_scroll_top();
        let focused = self.runtime.focus.borrow().values().find_map(|row| {
            row.token
                .filter(|_| row.handle.contains_focused(window, cx))
        });
        let mut indices = self.observations.borrow().clone();
        indices.extend(self.requested.iter().copied());
        let items: Vec<_> = indices
            .iter()
            .map(|&index| {
                (
                    index,
                    state.bounds_for_item(index).map(rect),
                    state.item_is_above_viewport(index),
                    state.item_is_below_viewport(index),
                )
            })
            .collect();
        let json = serde_json::json!({
            "ack": self.runtime.sequence.get(),
            "count": state.item_count(),
            "focused": focused,
            "top": [top.item_ix, f32::from(top.offset_in_item)],
            "at_end": state.is_scrolled_to_end(),
            "dragging": state.is_scrollbar_dragging(),
            "following": state.is_following_tail(),
            "offset": xy(state.scroll_px_offset_for_scrollbar()),
            "max": xy(state.max_offset_for_scrollbar()),
            "viewport": rect(state.viewport_bounds()),
            "items": items
        });
        let binding = self.binding;
        bridge()?
            .funcall::<_, _, bool>(
                "dispatch_list_report",
                (
                    binding.route,
                    binding.id,
                    binding.generation,
                    json.to_string(),
                ),
            )
            .map_err(|e| e.to_string())
    }

    pub(super) fn observer(self, failure: WindowGroup) -> AnyElement {
        // A sibling after the list sees finalized measurements without trying
        // to borrow ListState recursively from inside its own row callback.
        canvas(
            |_, _, _| (),
            move |_, _, window, cx| {
                if failure.failed() {
                    return;
                }
                match self.report(window, cx) {
                    Ok(true) => failure.wake(cx),
                    Ok(false) => {}
                    Err(reason) => {
                        failure.fail(reason, cx);
                        window.defer(cx, |window, _| window.remove_window());
                    }
                }
            },
        )
        .absolute()
        .size_full()
        .into_any_element()
    }
}
