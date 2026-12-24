use super::{View, WindowGroup, bridge};
use gpui::{App, AsyncApp};
use magnus::prelude::*;
use std::{cell::RefCell, rc::Rc};

#[derive(Default)]
struct State {
    app: Option<(AsyncApp, WindowGroup)>,
    waiting: Vec<String>,
}

/// Keeps URLs that the system delivers before the application context exists.
#[derive(Clone, Default)]
pub(super) struct Inbox(Rc<RefCell<State>>);

impl Inbox {
    pub(super) fn receive(&self, urls: Vec<String>) {
        let mut state = self.0.borrow_mut();
        let Some((app, group)) = &state.app else {
            state.waiting.extend(urls);
            return;
        };
        let group = group.clone();
        // The system can call during a borrow of the application, so deliver later.
        app.spawn(async move |cx| cx.update(|cx| deliver(urls, &group, cx)))
            .detach();
    }

    pub(super) fn start(&self, cx: &App, group: WindowGroup) {
        let mut state = self.0.borrow_mut();
        state.app = Some((cx.to_async(), group));
        let waiting = std::mem::take(&mut state.waiting);
        drop(state);
        if !waiting.is_empty() {
            self.receive(waiting);
        }
    }
}

fn deliver(urls: Vec<String>, group: &WindowGroup, cx: &mut App) {
    if group.failed() {
        return;
    }
    match bridge().and_then(|module| {
        module
            .funcall::<_, _, bool>("dispatch_open_urls", (urls,))
            .map_err(|e| e.to_string())
    }) {
        Ok(true) => group.resume(cx),
        Ok(false) => {}
        Err(message) => group.fail(message, cx),
    }
}

pub(super) fn reopen(group: &WindowGroup, cx: &mut App) {
    if cx.windows().is_empty() {
        if group.failed() {
            return;
        }
        match bridge().and_then(|module| {
            module
                .funcall::<_, _, bool>("dispatch_reopen", ())
                .map_err(|e| e.to_string())
        }) {
            Ok(true) => group.resume(cx),
            Ok(false) => {}
            Err(message) => group.fail(message, cx),
        }
        return;
    }
    for handle in cx.windows() {
        if let Some(handle) = handle.downcast::<View>() {
            // A window closed by an earlier callback has nothing left to notify.
            let _ = handle.update(cx, |view, _, cx| view.send_system("reopen", cx));
        }
    }
}
