#[cfg(target_os = "macos")]
pub fn stop(_: &mut gpui::App) {
    use objc2_app_kit::{NSApplication, NSEvent, NSEventModifierFlags, NSEventType};
    use objc2_foundation::{MainThreadMarker, NSPoint};

    // GPUI quit calls NSApplication.terminate, which exits the host Ruby VM.
    let app = NSApplication::sharedApplication(MainThreadMarker::new().expect("GPUI main thread"));
    app.stop(None);
    // Wake nextEvent if stop was called from a dispatch callback.
    if let Some(event) = NSEvent::otherEventWithType_location_modifierFlags_timestamp_windowNumber_context_subtype_data1_data2(
        NSEventType::ApplicationDefined, NSPoint::ZERO, NSEventModifierFlags::empty(), 0., 0, None, 0, 0, 0,
    ) {
        app.postEvent_atStart(&event, true);
    }
}

#[cfg(not(target_os = "macos"))]
pub fn stop(cx: &mut gpui::App) {
    cx.quit();
}

use crate::shutdown::{Next, Shutdown};
use gpui::{App, FocusHandle, Window};
use std::{
    cell::{Cell, RefCell},
    collections::HashMap,
    rc::Rc,
};

/// The single owner of the loop's termination policy. Never hold a mutable
/// borrow while closing a window: GPUI's close observers run synchronously.
#[derive(Clone)]
pub(crate) struct WindowGroup {
    state: Rc<RefCell<Shutdown>>,
    polling: Rc<Cell<bool>>,
    /// The last focus request each window carried out.
    focused: Rc<RefCell<HashMap<u64, u64>>>,
    pub(crate) drag: crate::window_drag::WindowDrag,
}

impl WindowGroup {
    pub fn new(count: usize) -> Self {
        Self {
            state: Rc::new(RefCell::new(Shutdown::new(count))),
            polling: Rc::default(),
            focused: Rc::default(),
            drag: Default::default(),
        }
    }

    pub fn failed(&self) -> bool {
        self.state.borrow().failed()
    }

    pub fn fail(&self, error: String, cx: &mut App) {
        self.state.borrow_mut().fail(error);
        self.check_later(cx);
    }

    /// A window closed. Ruby knows whether the application outlives the last one.
    pub fn closed(&self, route: u64, resident: bool, cx: &mut App) {
        self.focused.borrow_mut().remove(&route);
        self.state.borrow_mut().stay(resident);
        self.check_later(cx);
    }

    /// Give a control the focus after this draw. Frames repeat a request, so act on each
    /// number once and leave later moves by the user alone.
    pub fn grab(
        &self,
        route: u64,
        request: Option<u64>,
        handle: &FocusHandle,
        window: &mut Window,
        cx: &mut App,
    ) {
        let Some(request) = request else {
            return;
        };
        let mut focused = self.focused.borrow_mut();
        let last = focused.entry(route).or_default();
        if request <= *last {
            return;
        }
        *last = request;
        let handle = handle.clone();
        window.defer(cx, move |window, cx| window.focus(&handle, cx));
    }

    pub fn quitting(&self) -> bool {
        self.state.borrow().quitting()
    }

    pub fn quit(&self, cx: &mut App) {
        if self.quitting() {
            return;
        }
        self.announce_quit(false, cx);
        self.state.borrow_mut().quit();
        self.check_later(cx);
    }

    /// Continue after a callback. Without a window no timer runs, so open what it asked for.
    pub fn resume(&self, cx: &mut App) {
        if !cx.windows().is_empty() {
            self.wake(cx);
        } else if let Err(message) = crate::tick(cx, self) {
            self.fail(message, cx);
        }
    }

    pub fn opening(&self) -> Result<(), String> {
        self.state.borrow_mut().opening()
    }

    pub fn opened(&self, result: Result<(), String>, cx: &mut App) {
        self.state.borrow_mut().opened(result);
        if !self.failed() && !cx.windows().is_empty() {
            cx.activate(true);
            self.wake(cx);
        }
        self.check_later(cx);
    }

    pub fn check_later(&self, cx: &mut App) {
        let group = self.clone();
        cx.defer(move |cx| {
            let windows = cx.windows();
            let action = group.state.borrow_mut().next(windows.len());
            match action {
                Next::Wait => {}
                Next::Stop => stop(cx),
                Next::CloseAll => {
                    for handle in windows {
                        if let Err(err) = handle.update(cx, |_, window, _| window.remove_window()) {
                            // A sibling's close handler can already have removed this handle.
                            if cx
                                .windows()
                                .iter()
                                .any(|w| w.window_id() == handle.window_id())
                            {
                                group.state.borrow_mut().fail(err.to_string());
                            }
                        }
                    }
                }
            }
        });
    }

    pub fn wake(&self, cx: &mut App) {
        if self.failed() || self.polling.replace(true) {
            return;
        }
        let group = self.clone();
        cx.spawn(async move |cx| {
            loop {
                cx.background_executor()
                    .timer(std::time::Duration::from_millis(16))
                    .await;
                let busy = cx.update(|cx| {
                    if group.failed() || cx.windows().is_empty() {
                        return false;
                    }
                    match crate::tick(cx, &group) {
                        Ok(busy) => busy,
                        Err(message) => {
                            group.fail(message, cx);
                            false
                        }
                    }
                });
                if !busy {
                    group.polling.set(false);
                    break;
                }
            }
        })
        .detach();
    }

    /// Announce the quit once for the whole group. Closing windows after one
    /// failure would otherwise take the notice away from the others.
    pub fn watch_quit(&self, cx: &App) {
        let group = self.clone();
        cx.on_app_quit(move |cx| {
            group.announce_quit(true, cx);
            async {}
        })
        .detach();
    }

    fn announce_quit(&self, terminating: bool, cx: &mut App) {
        use magnus::prelude::*;

        if self.failed() {
            return;
        }
        if let Err(message) = crate::bridge().and_then(|module| {
            module
                .funcall::<_, _, magnus::Value>("dispatch_quit", (terminating,))
                .map_err(|e| e.to_string())
        }) {
            self.fail(message, cx);
        }
    }

    /// GPUI keeps one missing-text callback per application, so the group owns it.
    pub fn watch_text(&self, cx: &App) {
        use magnus::prelude::*;

        let group = self.clone();
        cx.on_missing_glyphs(move |missing, cx| {
            if group.failed() {
                return;
            }
            let characters: Vec<&str> = missing.iter().map(|glyph| glyph.grapheme()).collect();
            match crate::bridge().and_then(|module| {
                module
                    .funcall::<_, _, bool>("dispatch_missing_text", (characters,))
                    .map_err(|e| e.to_string())
            }) {
                Ok(true) => group.wake(cx),
                Ok(false) => {}
                Err(message) => group.fail(message, cx),
            }
        })
        .detach();
    }

    pub fn take_error(&self) -> Option<String> {
        self.state.borrow_mut().take_error()
    }
}
