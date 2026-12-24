use super::*;
use serde_json::{Value, json};
use std::collections::HashMap;

#[derive(Clone, Debug, PartialEq, Action, Deserialize)]
#[action(namespace = gpui_rb, no_json)]
pub(super) struct ScopeAction {
    name: String,
    payload: HashMap<String, Value>,
}

#[derive(Clone, Deserialize)]
#[serde(untagged)]
enum Binding {
    Name(String),
    WithPayload(ScopeAction),
}

impl Binding {
    fn action(&self) -> ScopeAction {
        match self {
            Self::Name(name) => ScopeAction {
                name: name.clone(),
                payload: HashMap::new(),
            },
            Self::WithPayload(action) => action.clone(),
        }
    }
}

// Test the linked GPUI implementation, not the build flags of this wrapper.
pub(super) fn debug_selectors() -> bool {
    let mut available = false;
    let _ = div().debug_selector(|| {
        available = true;
        String::new()
    });
    available
}

#[derive(Deserialize, PartialEq)]
#[serde(rename_all = "snake_case")]
enum Kind {
    Press,
    Release,
    PressOut,
    ReleaseOut,
    Move,
    Wheel,
    Exit,
    Pressure,
    Pinch,
    KeyDown,
    KeyUp,
    Modifiers,
    Back,
    Action,
    FocusIn,
    FocusOut,
}

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum HitTest {
    Normal,
    Occlude,
    ExceptScroll,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Area {
    Drag,
    Close,
    Max,
    Min,
}

#[derive(Deserialize)]
pub(super) struct Scope {
    grab: Option<u64>,
    id: usize,
    child: Box<Node>,
    capture: Vec<Kind>,
    bubble: Vec<Kind>,
    focusable: bool,
    key_context: Option<String>,
    debug_selector: Option<String>,
    in_focus: Option<u32>,
    button: Option<String>,
    window_control_area: Option<Area>,
    hit_test: HitTest,
    bindings: HashMap<String, Binding>,
}

const BUTTONS: [(MouseButton, &str); 5] = [
    (MouseButton::Left, "left"),
    (MouseButton::Middle, "middle"),
    (MouseButton::Right, "right"),
    (MouseButton::Navigate(NavigationDirection::Back), "back"),
    (
        MouseButton::Navigate(NavigationDirection::Forward),
        "forward",
    ),
];

fn mouse(pos: Point<Pixels>, button: Option<MouseButton>, modifiers: Modifiers) -> Value {
    let button = BUTTONS
        .iter()
        .find(|(b, _)| Some(*b) == button)
        .map(|pair| pair.1);
    json!({"x": f32::from(pos.x), "y": f32::from(pos.y), "button": button, "flags": interactive::flags(modifiers)})
}

fn pressed(e: &MouseDownEvent) -> Value {
    let mut data = mouse(e.position, Some(e.button), e.modifiers);
    data["click_count"] = json!(e.click_count);
    data["first_mouse"] = json!(e.first_mouse);
    data
}

fn released(e: &MouseUpEvent) -> Value {
    let mut data = mouse(e.position, Some(e.button), e.modifiers);
    data["click_count"] = json!(e.click_count);
    data
}

pub(super) fn stage(phase: TouchPhase) -> &'static str {
    match phase {
        TouchPhase::Started => "started",
        TouchPhase::Moved => "moved",
        TouchPhase::Ended => "ended",
        TouchPhase::Cancelled => "cancelled",
    }
}

/// A scope's focus outlives redraws, and so do the listeners that belong to it.
struct ScopeFocus {
    handle: FocusHandle,
    // Whether the latest frame asked to hear focus arrive and leave.
    wanted: [bool; 2],
    _listeners: [Subscription; 2],
}

impl ScopeFocus {
    fn new(id: usize, view: WeakEntity<View>, window: &mut Window, cx: &mut Context<Self>) -> Self {
        let handle = cx.focus_handle().tab_stop(true);
        let announce = |index: usize, kind: &'static str| {
            let (view, scope) = (view.clone(), cx.weak_entity());
            move |window: &mut Window, cx: &mut App| {
                let wanted = scope.read_with(cx, |scope, _| scope.wanted[index]);
                if !wanted.unwrap_or(false) {
                    return;
                }
                let route = Route {
                    id,
                    phase: "bubble",
                };
                // A closed window has no view left to notify.
                let _ = view.update(cx, |view, cx| route.emit(view, window, cx, kind, json!({})));
            }
        };
        let (entered, left) = (announce(0, "focus_in"), announce(1, "focus_out"));
        let listeners = [
            window.on_focus_in(&handle, cx, entered),
            window.on_focus_out(&handle, cx, move |_, window, cx| left(window, cx)),
        ];
        Self {
            handle,
            wanted: [false; 2],
            _listeners: listeners,
        }
    }
}

fn key(stroke: &Keystroke, repeat: bool) -> Value {
    json!({"key": stroke.key.to_ascii_lowercase(), "repeat": repeat, "character": stroke.key_char,
        "flags": interactive::flags(stroke.modifiers) | u8::from(stroke.modifiers.function) << 4})
}

#[derive(Clone, Copy)]
struct Route {
    id: usize,
    phase: &'static str,
}

impl Route {
    fn emit(
        self,
        view: &mut View,
        window: &mut Window,
        cx: &mut Context<View>,
        kind: &'static str,
        data: Value,
    ) -> bool {
        if view.failure.failed() {
            return false;
        }
        let response = bridge().and_then(|module| {
            module
                .funcall::<_, _, u8>(
                    "dispatch_scoped_event",
                    (view.route, self.id, self.phase, kind, data.to_string()),
                )
                .map_err(|e| e.to_string())
        });
        match response {
            Ok(bits) => {
                // GPUI can report focus while it dispatches another event, whose
                // propagation these answers would change.
                let bits = if kind.starts_with("focus_") { 0 } else { bits };
                if bits & 2 != 0 {
                    window.prevent_default();
                }
                if bits & 1 != 0 {
                    cx.stop_propagation();
                } else if kind == "action" && self.phase == "bubble" {
                    cx.propagate();
                }
                view.failure.wake(cx);
                bits == 0
            }
            Err(error) => {
                cx.stop_propagation();
                view.apply_result(Err(error), window, cx);
                false
            }
        }
    }
}

impl Scope {
    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let mut el = div()
            .id(("event-scope", self.id))
            .child(self.child.element(route, failure, window, cx));
        el = match self.hit_test {
            HitTest::Normal => el,
            HitTest::Occlude => el.occlude(),
            HitTest::ExceptScroll => el.block_mouse_except_scroll(),
        };
        if let Some(area) = self.window_control_area {
            el = el.window_control_area(match area {
                Area::Drag => WindowControlArea::Drag,
                Area::Close => WindowControlArea::Close,
                Area::Min => WindowControlArea::Min,
                Area::Max => WindowControlArea::Max,
            });
        }
        if let Some(selector) = &self.debug_selector {
            el = el.debug_selector(|| selector.clone());
        }
        if let Some(context) = &self.key_context {
            el = el.key_context(context.as_str());
        }
        let focus = if self.focusable {
            let (id, view) = (self.id, cx.weak_entity());
            let state = window.use_keyed_state(("scope-focus", id), cx, |window, cx| {
                ScopeFocus::new(id, view, window, cx)
            });
            let wanted = [Kind::FocusIn, Kind::FocusOut].map(|kind| self.bubble.contains(&kind));
            let focus = state.update(cx, |state, _| {
                state.wanted = wanted;
                state.handle.clone()
            });
            failure.grab(route, self.grab, &focus, window, cx);
            el = el
                .track_focus(&focus)
                .border_1()
                .border_color(rgba(0x00000000))
                .focus(|s| s.border_color(rgb(0x265fa8)));
            Some(focus)
        } else {
            None
        };
        if let Some(color) = self.in_focus {
            el = el.in_focus(|style| style.bg(rgb(color)));
        }
        let element = el.interactivity();
        let filter = BUTTONS
            .iter()
            .find(|(_, name)| self.button.as_deref() == Some(*name))
            .map(|pair| pair.0);
        for (phase, kinds) in [("capture", &self.capture), ("bubble", &self.bubble)] {
            let target = Route { id: self.id, phase };
            let capture = phase == "capture";
            macro_rules! listen {
                ($kind:literal, $e:ident : $ty:ty, $data:expr) => {
                    cx.listener(move |view, $e: &$ty, window, cx| {
                        target.emit(view, window, cx, $kind, $data);
                    })
                };
            }
            if kinds.contains(&Kind::Press) {
                let focus = focus.clone();
                let handler = cx.listener(move |view, e: &MouseDownEvent, window, cx| {
                    let propagate = target.emit(view, window, cx, "press", pressed(e));
                    // Stopping the bubble also skips GPUI's own later focus listener.
                    // Keep that default action unless a callback explicitly cancelled it.
                    if !propagate
                        && !capture
                        && !view.failure.failed()
                        && !window.default_prevented()
                        && let Some(handle) = &focus
                    {
                        window.focus(handle, cx);
                        window.prevent_default();
                    }
                });
                if capture {
                    element.capture_any_mouse_down(handler);
                } else if let Some(button) = filter {
                    element.on_mouse_down(button, handler);
                } else {
                    element.on_any_mouse_down(handler);
                }
            }
            if kinds.contains(&Kind::Release) {
                let handler = listen!("release", e: MouseUpEvent, released(e));
                if capture {
                    element.capture_any_mouse_up(handler);
                } else if let Some(button) = filter {
                    element.on_mouse_up(button, handler);
                } else {
                    element.on_any_mouse_up(handler);
                }
            }
            if kinds.contains(&Kind::PressOut) {
                element.on_mouse_down_out(listen!("press_out", e: MouseDownEvent, pressed(e)));
            }
            if kinds.contains(&Kind::ReleaseOut) {
                for (button, _) in BUTTONS {
                    if filter.is_none() || filter == Some(button) {
                        element.on_mouse_up_out(
                            button,
                            listen!("release_out", e: MouseUpEvent, released(e)),
                        );
                    }
                }
            }
            if kinds.contains(&Kind::Exit) {
                element.on_mouse_exit(listen!("exit", e: MouseExitEvent, mouse(e.position, e.pressed_button, e.modifiers)));
            }
            if kinds.contains(&Kind::Move) {
                element.on_mouse_move(listen!("move", e: MouseMoveEvent, mouse(e.position, e.pressed_button, e.modifiers)));
            }
            if kinds.contains(&Kind::Wheel) {
                element.on_scroll(cx.listener(move |view, e: &ScrollEvent, window, cx| {
                    let delta = e.delta.pixel_delta(window.line_height());
                    let mut data = mouse(e.position, None, e.modifiers);
                    data["delta_x"] = json!(f32::from(delta.x));
                    data["delta_y"] = json!(f32::from(delta.y));
                    data["stage"] = json!(stage(e.touch_phase));
                    target.emit(view, window, cx, "wheel", data);
                }));
            }
            if kinds.contains(&Kind::Pressure) {
                let handler = listen!("pressure", e: MousePressureEvent, {
                    let mut data = mouse(e.position, None, e.modifiers);
                    data["pressure"] = json!(e.pressure);
                    data["stage"] = json!(match e.stage { PressureStage::Zero => "zero", PressureStage::Normal => "normal", PressureStage::Force => "force" });
                    data
                });
                if capture {
                    element.capture_mouse_pressure(handler);
                } else {
                    element.on_mouse_pressure(handler);
                }
            }
            if kinds.contains(&Kind::Pinch) {
                let handler = listen!("pinch", e: PinchEvent, {
                    let mut data = mouse(e.position, None, e.modifiers);
                    data["delta"] = json!(e.delta);
                    data["stage"] = json!(stage(e.phase));
                    data
                });
                if capture {
                    element.capture_pinch(handler);
                } else {
                    element.on_pinch(handler);
                }
            }
            if kinds.contains(&Kind::Back) {
                element.on_back_gesture(listen!("back", e: BackGestureEvent, {
                    let stage = match e.phase { BackGesturePhase::Started => "started", BackGesturePhase::Progressed => "progressed", BackGesturePhase::Committed => "committed", BackGesturePhase::Cancelled => "cancelled" };
                    json!({"x": f32::from(e.start_position.x), "y": f32::from(e.start_position.y), "progress": e.progress, "stage": stage})
                }));
            }
            if kinds.contains(&Kind::Modifiers) {
                element.on_modifiers_changed(listen!("modifiers", e: ModifiersChangedEvent, json!({"flags": interactive::flags(e.modifiers) | u8::from(e.modifiers.function) << 4, "capslock": e.capslock.on})));
            }
            if kinds.contains(&Kind::KeyUp) {
                let handler = listen!("key_up", e: KeyUpEvent, key(&e.keystroke, false));
                if capture {
                    element.capture_key_up(handler);
                } else {
                    element.on_key_up(handler);
                }
            }
            if capture && kinds.contains(&Kind::KeyDown) {
                element.capture_key_down(
                    listen!("key_down", e: KeyDownEvent, key(&e.keystroke, e.is_held)),
                );
            }
            let observe = kinds.contains(&Kind::KeyDown);
            if !capture && (observe || !self.bindings.is_empty()) {
                let bindings = self.bindings.clone();
                element.on_key_down(cx.listener(move |view, e: &KeyDownEvent, window, cx| {
                    if observe
                        && !target.emit(view, window, cx, "key_down", key(&e.keystroke, e.is_held))
                    {
                        return;
                    }
                    if e.is_held || e.prefer_character_input || bindings.is_empty() {
                        return;
                    }
                    match chord::press(view, target.id, &e.keystroke, bindings.keys(), window, cx) {
                        // Outer scopes may share the stroke, so a waiting scope lets it
                        // pass. View::shortcut stops it at the root.
                        chord::Match::None | chord::Match::Waiting => {}
                        chord::Match::Found(name) => {
                            cx.stop_propagation();
                            window.dispatch_action(Box::new(bindings[&name].action()), cx);
                        }
                    }
                }));
            }
            if kinds.contains(&Kind::Action) {
                let next = listen!("action", _e: NextControl, json!({"action": "next_control"}));
                let custom = listen!("action", e: ScopeAction, json!({"action": e.name, "payload": e.payload}));
                if capture {
                    element.capture_action(next);
                    element.capture_action(custom);
                    element.capture_action(listen!("action", _e: PreviousControl, json!({"action": "previous_control"})));
                } else {
                    element.on_action(next);
                    element.on_action(custom);
                    let previous = listen!("action", _e: (), json!({"action": "previous_control"}));
                    element.on_boxed_action(&PreviousControl, move |_, window, cx| {
                        previous(&(), window, cx)
                    });
                }
            }
        }
        el.into_any_element()
    }
}
