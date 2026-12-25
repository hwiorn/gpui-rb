use super::*;
use std::{
    cell::{Cell, RefCell},
    rc::Rc,
};

#[derive(Deserialize, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Event {
    Press,
    Release,
    #[serde(rename = "release_out")]
    ReleaseOut,
    Move,
    Wheel,
    Pressure,
    #[serde(rename = "key_down")]
    KeyDown,
    #[serde(rename = "key_up")]
    KeyUp,
}

#[derive(Deserialize)]
pub(super) struct Surface {
    id: usize,
    events: Vec<Event>,
    focus_slot: Option<usize>,
    press_slot: usize,
    grab: Option<u64>,
    #[serde(default)]
    capture: bool,
    child: Box<Node>,
}

#[derive(Clone)]
struct Target {
    id: usize,
    bounds: Rc<Cell<Option<Bounds<Pixels>>>>,
    focus: Option<FocusHandle>,
    // Accept events outside the bounds while this surface owns the press.
    captured: bool,
}

struct Pointer {
    kind: &'static str,
    position: Point<Pixels>,
    delta: Point<Pixels>,
    button: Option<MouseButton>,
    modifiers: Modifiers,
    clicks: usize,
    first: bool,
    stage: Option<&'static str>,
}

/// How an element was clicked. The default stands for commands and menus.
#[derive(Clone, Copy)]
pub(super) struct Click {
    pub(super) count: usize,
    pub(super) flags: u8,
    pub(super) key: Option<&'static str>,
    pub(super) place: Option<(f32, f32)>,
    pub(super) first: bool,
}

impl Default for Click {
    fn default() -> Self {
        Self {
            count: 1,
            flags: 0,
            key: None,
            place: None,
            first: false,
        }
    }
}

impl From<&ClickEvent> for Click {
    fn from(event: &ClickEvent) -> Self {
        Self {
            count: event.click_count().max(1),
            flags: flags(event.modifiers()),
            key: match event {
                ClickEvent::Keyboard(press) => Some(match press.button {
                    KeyboardButton::Enter => "enter",
                    KeyboardButton::Space => "space",
                }),
                _ => None,
            },
            place: Some((event.position().x.into(), event.position().y.into())),
            first: event.first_focus(),
        }
    }
}

/// The function modifier is reported with keys only. Chords compare the plain flags.
fn key_flags(m: Modifiers) -> u8 {
    flags(m) | (m.function as u8) << 4
}

pub(super) fn flags(m: Modifiers) -> u8 {
    m.shift as u8 | (m.alt as u8) << 1 | (m.control as u8) << 2 | (m.platform as u8) << 3
}

impl Target {
    fn key(
        &self,
        view: &mut View,
        stroke: &Keystroke,
        down: bool,
        repeat: bool,
        window: &mut Window,
        cx: &mut Context<View>,
    ) {
        if stroke.key == "tab" || view.failure.failed() {
            return;
        }
        let kind = if down { "key_down" } else { "key_up" };
        // Observe the focused key without stopping application shortcuts.
        let result = bridge().and_then(|module| {
            module
                .funcall::<_, _, Option<String>>(
                    "dispatch_key",
                    (
                        view.route,
                        self.id,
                        kind,
                        stroke.key.to_ascii_lowercase(),
                        key_flags(stroke.modifiers),
                        repeat,
                        stroke.key_char.as_deref(),
                    ),
                )
                .map_err(|e| e.to_string())
        });
        finish(result, view, window, cx);
    }

    fn dispatch(
        &self,
        view: &mut View,
        event: Pointer,
        window: &mut Window,
        cx: &mut Context<View>,
    ) {
        let Some(bounds) = self.bounds.get() else {
            return;
        };
        let outside = event.kind == "release_out";
        if view.failure.failed()
            || (!outside && !self.captured && !bounds.contains(&event.position))
        {
            return;
        }
        // Consuming the press skips the div's automatic focus listener.
        if event.kind == "press" {
            if let Some(focus) = &self.focus {
                window.focus(focus, cx);
            }
        }
        // GPUI ends pressed states on a release, so let a captured one pass.
        if !outside && !(self.captured && event.kind == "release") {
            cx.stop_propagation();
        }
        let pos = event.position - bounds.origin;
        let coords: Vec<f64> = [pos.x, pos.y, event.delta.x, event.delta.y]
            .map(|value| f32::from(value) as f64)
            .to_vec();
        let flags = flags(event.modifiers);
        let button = event.button.map(|button| match button {
            MouseButton::Left => "left",
            MouseButton::Middle => "middle",
            MouseButton::Right => "right",
            MouseButton::Navigate(NavigationDirection::Back) => "back",
            MouseButton::Navigate(NavigationDirection::Forward) => "forward",
        });
        let result = bridge().and_then(|module| {
            module
                .funcall::<_, _, Option<String>>(
                    "dispatch_pointer",
                    (
                        view.route,
                        self.id,
                        event.kind,
                        coords,
                        button,
                        flags,
                        event.clicks,
                        event.first,
                        event.stage,
                    ),
                )
                .map_err(|e| e.to_string())
        });
        if outside {
            // Capture runs for every non-hovered surface. Only a matching press
            // returns a patch (possibly empty); no owner must leave the event alone.
            if matches!(result, Ok(None)) {
                return;
            }
            cx.stop_propagation();
        }
        finish(result, view, window, cx);
    }

    fn release(
        &self,
        view: &mut View,
        e: &MouseUpEvent,
        outside: bool,
        window: &mut Window,
        cx: &mut Context<View>,
    ) {
        self.dispatch(
            view,
            Pointer {
                kind: if outside { "release_out" } else { "release" },
                position: e.position,
                button: Some(e.button),
                modifiers: e.modifiers,
                delta: Point::default(),
                clicks: e.click_count,
                first: false,
                stage: None,
            },
            window,
            cx,
        );
    }
}

// Who accepted the latest press of each button. A press belongs to one surface, or to
// a control, and stays hidden from every surface around it. Slots survive redraws, so
// ownership does not depend on where anything is painted.
#[derive(Default)]
pub(super) struct Gestures(std::collections::HashMap<MouseButton, Owner>);

struct Owner {
    // None when a control, not a surface, took the press.
    slot: Option<usize>,
    ancestors: Rc<[usize]>,
    captured: bool,
}

thread_local! {
    // Slots of the surfaces enclosing the element tree that is being built.
    static ENCLOSING: RefCell<Vec<usize>> = const { RefCell::new(Vec::new()) };
}

fn enclosing() -> Rc<[usize]> {
    ENCLOSING.with_borrow(|slots| slots.as_slice().into())
}

impl Gestures {
    pub(super) fn begin(&mut self, button: MouseButton) {
        self.0.remove(&button);
    }

    fn taken_inside(&self, button: MouseButton, slot: usize) -> bool {
        self.0
            .get(&button)
            .is_some_and(|owner| owner.ancestors.contains(&slot))
    }

    fn captured_by(&self, button: MouseButton, slot: usize) -> bool {
        self.0
            .get(&button)
            .is_some_and(|owner| owner.captured && owner.slot == Some(slot))
    }

    fn captured(&self, button: Option<MouseButton>) -> bool {
        button
            .and_then(|button| self.0.get(&button))
            .is_some_and(|owner| owner.captured)
    }

    // Relatives of the owner stay silent. Unrelated surfaces still hear releases of
    // presses made elsewhere.
    fn hears_release(&self, button: MouseButton, slot: usize, ancestors: &[usize]) -> bool {
        self.0.get(&button).is_none_or(|owner| {
            // The capture listeners deliver this one.
            if owner.captured {
                return false;
            }
            !owner.ancestors.contains(&slot)
                && owner.slot.is_none_or(|owner| !ancestors.contains(&owner))
        })
    }
}

type PressListener = dyn Fn(&mut View, &MouseDownEvent, &mut Window, &mut Context<View>);

// Keep a press on a child control, and its release, away from enclosing surfaces.
pub(super) fn take_press() -> Box<PressListener> {
    let ancestors = enclosing();
    Box::new(move |view, e, _, _| {
        let owner = Owner {
            slot: None,
            ancestors: ancestors.clone(),
            captured: false,
        };
        view.gestures.0.insert(e.button, owner);
    })
}

pub(super) fn own_press() -> Box<PressListener> {
    let take = take_press();
    Box::new(move |view, e, window, cx| {
        take(view, e, window, cx);
        cx.stop_propagation();
    })
}

pub(super) fn finish(
    result: Result<Option<String>, String>,
    view: &mut View,
    window: &mut Window,
    cx: &mut Context<View>,
) {
    let update = match result {
        Ok(None) => {
            view.failure.wake(cx);
            return;
        }
        Ok(Some(json)) => apply_update(&mut view.root, &json),
        Err(e) => Err(e),
    };
    view.apply_result(update, window, cx);
}

impl Surface {
    /// Hear every move and the release while this surface owns the press. Listeners of an
    /// element need a hovered hitbox, which clipping, popups and key presses take away,
    /// and GPUI's own capture ends at the next redraw.
    fn capture_listeners(&self, target: &Target, cx: &mut Context<View>) -> impl IntoElement {
        let slot = self.press_slot;
        let moves = self.events.contains(&Event::Move);
        let releases = self.events.contains(&Event::Release);
        let view = cx.entity().downgrade();
        let target = Target {
            captured: true,
            ..target.clone()
        };
        canvas(
            |_, _, _| {},
            move |_, _, window, _| {
                if moves {
                    let (view, target) = (view.clone(), target.clone());
                    window.on_mouse_event(move |e: &MouseMoveEvent, phase, window, cx| {
                        let Some(button) = e.pressed_button.filter(|_| phase.capture()) else {
                            return;
                        };
                        // A closed window has no view left to notify.
                        let _ = view.update(cx, |view, cx| {
                            if view.gestures.captured_by(button, slot) {
                                let event = Pointer {
                                    kind: "move",
                                    position: e.position,
                                    button: Some(button),
                                    modifiers: e.modifiers,
                                    delta: Point::default(),
                                    clicks: 0,
                                    first: false,
                                    stage: None,
                                };
                                target.dispatch(view, event, window, cx);
                            }
                        });
                    });
                }
                if releases {
                    window.on_mouse_event(move |e: &MouseUpEvent, phase, window, cx| {
                        if !phase.capture() {
                            return;
                        }
                        let _ = view.update(cx, |view, cx| {
                            if view.gestures.captured_by(e.button, slot) {
                                target.release(view, e, false, window, cx);
                            }
                        });
                    });
                }
            },
        )
        .absolute()
        .size_0()
    }

    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let bounds = Rc::new(Cell::new(None));
        let focus = self.focus_slot.map(|slot| {
            let state = window.use_keyed_state(("surface-focus", slot), cx, |_, cx| {
                cx.focus_handle().tab_stop(true)
            });
            state.read(cx).clone()
        });
        let target = Target {
            id: self.id,
            bounds: bounds.clone(),
            focus: focus.clone(),
            captured: false,
        };
        if let Some(focus) = &focus {
            failure.grab(route, self.grab, focus, window, cx);
        }
        let slot = self.press_slot;
        let capture = self.capture;
        let ancestors = enclosing();
        ENCLOSING.with_borrow_mut(|slots| slots.push(slot));
        let child = self.child.element(route, failure, window, cx);
        ENCLOSING.with_borrow_mut(|slots| slots.pop());
        let mut wrapper = div()
            .child(child)
            .on_children_prepainted(move |children, _, _| bounds.set(children.first().copied()));
        let press = self.events.contains(&Event::Press);
        if press || capture || self.events.contains(&Event::Release) {
            let chain = ancestors.clone();
            let target = target.clone();
            wrapper.interactivity().on_any_mouse_down(cx.listener(
                move |view, e: &MouseDownEvent, window, cx| {
                    if view.gestures.taken_inside(e.button, slot) {
                        cx.stop_propagation();
                        return;
                    }
                    if target.bounds.get().is_some_and(|b| b.contains(&e.position)) {
                        let owner = Owner {
                            slot: Some(slot),
                            ancestors: chain.clone(),
                            captured: capture,
                        };
                        view.gestures.0.insert(e.button, owner);
                    }
                    if !press {
                        return;
                    }
                    target.dispatch(
                        view,
                        Pointer {
                            kind: "press",
                            position: e.position,
                            button: Some(e.button),
                            modifiers: e.modifiers,
                            delta: Point::default(),
                            clicks: e.click_count,
                            first: e.first_mouse,
                            stage: None,
                        },
                        window,
                        cx,
                    )
                },
            ));
        }
        let track = self.events.contains(&Event::ReleaseOut);
        if self.events.contains(&Event::Release) {
            let target = target.clone();
            wrapper.interactivity().on_any_mouse_up(cx.listener(
                move |view, e: &MouseUpEvent, window, cx| {
                    if !view.gestures.hears_release(e.button, slot, &ancestors) {
                        return;
                    }
                    // The wrapper may stretch beyond its child's actual hit area.
                    let outside = track
                        && target
                            .bounds
                            .get()
                            .is_some_and(|b| !b.contains(&e.position));
                    target.release(view, e, outside, window, cx);
                },
            ));
        }
        if track {
            for button in [
                MouseButton::Left,
                MouseButton::Right,
                MouseButton::Middle,
                MouseButton::Navigate(NavigationDirection::Back),
                MouseButton::Navigate(NavigationDirection::Forward),
            ] {
                let target = target.clone();
                wrapper.interactivity().on_mouse_up_out(
                    button,
                    cx.listener(move |view, e: &MouseUpEvent, window, cx| {
                        target.release(view, e, true, window, cx);
                    }),
                );
            }
        }
        if self.events.contains(&Event::Move) {
            let target = target.clone();
            wrapper.interactivity().on_mouse_move(cx.listener(
                move |view, e: &MouseMoveEvent, window, cx| {
                    if view.gestures.captured(e.pressed_button) {
                        return;
                    }
                    target.dispatch(
                        view,
                        Pointer {
                            kind: "move",
                            position: e.position,
                            button: e.pressed_button,
                            modifiers: e.modifiers,
                            delta: Point::default(),
                            clicks: 0,
                            first: false,
                            stage: None,
                        },
                        window,
                        cx,
                    )
                },
            ));
        }
        if capture {
            wrapper = wrapper.child(self.capture_listeners(&target, cx));
        }
        if self.events.contains(&Event::Pressure) {
            let target = target.clone();
            wrapper.interactivity().on_mouse_pressure(cx.listener(
                move |view, e: &MousePressureEvent, window, cx| {
                    if view.failure.failed()
                        || !target.bounds.get().is_some_and(|b| b.contains(&e.position))
                    {
                        return;
                    }
                    cx.stop_propagation();
                    let stage = match e.stage {
                        PressureStage::Zero => 0,
                        PressureStage::Normal => 1,
                        PressureStage::Force => 2,
                    };
                    let result = bridge().and_then(|module| {
                        module
                            .funcall::<_, _, Option<String>>(
                                "dispatch_pressure",
                                (view.route, target.id, e.pressure as f64, stage),
                            )
                            .map_err(|e| e.to_string())
                    });
                    finish(result, view, window, cx);
                },
            ));
        }
        if self.events.contains(&Event::Wheel) {
            let target = target.clone();
            wrapper.interactivity().on_scroll(cx.listener(
                move |view, e: &ScrollEvent, window, cx| {
                    target.dispatch(
                        view,
                        Pointer {
                            kind: "wheel",
                            position: e.position,
                            button: None,
                            modifiers: e.modifiers,
                            delta: e.delta.pixel_delta(window.line_height()),
                            clicks: 0,
                            first: false,
                            stage: Some(event_scope::stage(e.touch_phase)),
                        },
                        window,
                        cx,
                    )
                },
            ));
        }
        let Some(focus) = focus else {
            return wrapper.into_any_element();
        };
        if self.events.contains(&Event::KeyDown) {
            let target = target.clone();
            wrapper =
                wrapper.on_key_down(cx.listener(move |view, e: &KeyDownEvent, window, cx| {
                    target.key(view, &e.keystroke, true, e.is_held, window, cx)
                }));
        }
        if self.events.contains(&Event::KeyUp) {
            wrapper = wrapper.on_key_up(cx.listener(move |view, e: &KeyUpEvent, window, cx| {
                target.key(view, &e.keystroke, false, false, window, cx)
            }));
        }
        wrapper
            .track_focus(&focus)
            .border_1()
            .border_color(rgba(0x00000000))
            .focus(|style| style.border_color(rgb(0x265fa8)))
            .into_any_element()
    }
}
