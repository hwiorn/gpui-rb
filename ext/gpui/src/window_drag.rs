//! While a button is held, the system sends every pointer event to the window it was pressed in.
//! Pass those of a payload drag on to the window under the pointer, where GPUI finds the
//! application-wide drag and treats it as that window's own.
use gpui::*;
use std::{cell::Cell, rc::Rc};

#[derive(Clone)]
pub(crate) struct WindowDrag {
    source: Rc<Cell<Option<u64>>>,
    /// The other window under the pointer.
    over: Rc<Cell<Option<AnyWindowHandle>>>,
    /// Whether the current event moved the pointer from the source window onto another one.
    entered: Rc<Cell<bool>>,
    /// Windows from front to back, where the system tells.
    pub(crate) stack: fn(&App) -> Option<Vec<AnyWindowHandle>>,
}

impl Default for WindowDrag {
    fn default() -> Self {
        Self {
            source: Rc::default(),
            over: Rc::default(),
            entered: Rc::default(),
            stack: App::window_stack,
        }
    }
}

impl WindowDrag {
    /// Only payloads travel. Dock tabs and dividers mean nothing elsewhere.
    pub(crate) fn start(&self, route: u64) {
        self.source.set(Some(route));
    }

    /// Whether another window covers the pointer of the drag that began in this one.
    pub(crate) fn covered(&self, route: u64) -> bool {
        self.source.get() == Some(route) && self.over.get().is_some()
    }

    /// Whether this event is the one that covered the pointer.
    pub(crate) fn entered(&self) -> bool {
        self.entered.get()
    }

    pub(crate) fn listen(&self, route: u64, window: &mut Window) {
        let drag = self.clone();
        window.on_mouse_event(move |_: &MouseDownEvent, phase, _, cx| {
            // The system can end a drag without a release, such as one that became a file drag.
            // Another button can also be pressed during one.
            if phase.capture() && !cx.has_active_drag() {
                drag.source.set(None);
                drag.over.set(None);
            }
        });
        let drag = self.clone();
        window.on_mouse_event(move |event: &MouseMoveEvent, phase, window, cx| {
            if phase.capture() && drag.source.get() == Some(route) {
                let event = event.clone();
                drag.forward(event.position, window, cx, move |position, inside| {
                    PlatformInput::MouseMove(MouseMoveEvent {
                        position,
                        pressed_button: event.pressed_button.filter(|_| inside),
                        ..event
                    })
                });
            }
        });
        let drag = self.clone();
        window.on_mouse_event(move |event: &MouseUpEvent, phase, window, cx| {
            if drag.source.get() != Some(route) {
                return;
            }
            if phase.capture() {
                let event = event.clone();
                drag.forward(event.position, window, cx, move |position, _| {
                    PlatformInput::MouseUp(MouseUpEvent { position, ..event })
                });
            } else {
                drag.source.set(None);
                drag.over.set(None);
            }
        });
    }

    fn forward(
        &self,
        position: Point<Pixels>,
        window: &mut Window,
        cx: &mut App,
        event: impl Fn(Point<Pixels>, bool) -> PlatformInput,
    ) {
        if !cx.has_active_drag() {
            return;
        }
        let found = self.target(position, window, cx);
        let over = found.map(|(handle, _)| handle);
        let left = self.over.replace(over);
        self.entered.set(left.is_none() && over.is_some());
        if left == over && over.is_none() {
            return;
        }
        if left != over
            && let Some(left) = left
        {
            // Always a movement: a release would end the drag before its target sees it.
            // Without a button, because GPUI starts the system's file drag from any window that
            // sees a pressed movement outside of itself, and only the source window can.
            // A closed window has nothing left to clear.
            let _ = left.update(cx, |_, window, cx| {
                let outside = MouseMoveEvent {
                    position: point(px(-1.), px(-1.)),
                    pressed_button: None,
                    modifiers: Modifiers::default(),
                };
                window.dispatch_event(PlatformInput::MouseMove(outside), cx);
                window.refresh();
            });
        }
        if let Some((handle, position)) = found {
            let _ = handle.update(cx, |_, window, cx| {
                // The title bar lies outside of the content.
                let area = Bounds::new(Point::default(), window.viewport_size());
                window.dispatch_event(event(position, area.contains(&position)), cx);
                window.refresh();
            });
        }
        // The other window may have stopped its own copy. This one still has listeners to run,
        // and a preview to paint or to clear.
        cx.propagate();
        window.refresh();
    }

    /// The other window under the pointer, unless this one is in front there, and the pointer
    /// in its coordinates.
    fn target(
        &self,
        position: Point<Pixels>,
        window: &Window,
        cx: &mut App,
    ) -> Option<(AnyWindowHandle, Point<Pixels>)> {
        // Wayland tells no application where its windows are.
        if cx.compositor_name().eq_ignore_ascii_case("wayland") {
            return None;
        }
        let place = content(window) + position;
        let display = window.display(cx).map(|display| display.id());
        let source = window.window_handle();
        let windows = (self.stack)(cx).unwrap_or_else(|| {
            // Without an order, prefer the window that is dragged from, then the newest.
            let mut windows = cx.windows();
            windows.sort_by_key(|other| {
                (
                    *other != source,
                    std::cmp::Reverse(other.window_id().as_u64()),
                )
            });
            windows
        });
        for handle in windows {
            // The first window at that place covers the others, also with its title bar.
            if handle == source {
                if window.bounds().contains(&place) {
                    return None;
                }
                continue;
            }
            let found = handle.update(cx, |_, window, cx| {
                let same = window.display(cx).map(|display| display.id()) == display;
                (same && window.bounds().contains(&place)).then(|| place - content(window))
            });
            if let Ok(Some(inner)) = found {
                return Some((handle, inner));
            }
        }
        None
    }
}

/// Where the content of a window starts on the screen. Its bounds include a title bar on top.
fn content(window: &Window) -> Point<Pixels> {
    let bounds = window.bounds();
    bounds.origin + point(px(0.), bounds.size.height - window.viewport_size().height)
}
