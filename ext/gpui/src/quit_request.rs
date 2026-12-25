//! Cmd-Q, the Dock and logging out end a macOS application without closing its windows,
//! and GPUI does not ask. Answer the system's question with every window's `on_close_request`.
use crate::lifecycle::WindowGroup;
use gpui::AsyncApp;
use magnus::prelude::*;

/// Whether the application may end now. The question itself never borrows the `App`,
/// because the system can ask at any moment.
#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
pub(crate) fn allowed(group: &WindowGroup, cx: &AsyncApp) -> bool {
    // An application that is already ending has nothing left to ask.
    if group.failed() || group.quitting() {
        return true;
    }
    let answer = crate::bridge().and_then(|module| {
        module
            .funcall::<_, _, bool>("dispatch_quit_request", ())
            .map_err(|error| error.to_string())
    });
    if let Ok(true) = answer {
        return true;
    }
    // The refusing window may have asked for a prompt.
    let group = group.clone();
    cx.spawn(async move |cx| {
        cx.update(|cx| match answer {
            Err(message) => group.fail(message, cx),
            Ok(_) => group.wake(cx),
        })
    })
    .detach();
    false
}

#[cfg(target_os = "macos")]
pub(crate) use macos::{install, listen};

#[cfg(target_os = "macos")]
mod macos {
    use super::{AsyncApp, WindowGroup};
    use objc2::{
        ffi,
        runtime::{AnyClass, AnyObject, Imp, Sel},
        sel,
    };
    use std::{cell::RefCell, ptr};

    const CANCEL: usize = 0;
    const NOW: usize = 1;

    thread_local! {
        static RUNNING: RefCell<Option<(WindowGroup, AsyncApp)>> = const { RefCell::new(None) };
    }

    /// Answer for this application from now on.
    pub(crate) fn listen(group: WindowGroup, cx: &gpui::App) {
        RUNNING.set(Some((group, cx.to_async())));
    }

    /// Add the question to GPUI's application delegate, which leaves it out.
    pub(crate) fn install() -> Result<(), &'static str> {
        let class = AnyClass::get(c"GPUIApplicationDelegate")
            .ok_or("GPUI's application delegate is missing")?;
        let method: extern "C-unwind" fn(*mut AnyObject, Sel, *mut AnyObject) -> usize =
            should_terminate;
        // SAFETY: the function matches the encoding: an unsigned long from self, _cmd and an object.
        // Adding a method never replaces one, so a later GPUI that answers itself wins.
        unsafe {
            let method = std::mem::transmute::<
                extern "C-unwind" fn(*mut AnyObject, Sel, *mut AnyObject) -> usize,
                Imp,
            >(method);
            ffi::class_addMethod(
                ptr::from_ref(class).cast_mut(),
                sel!(applicationShouldTerminate:),
                method,
                c"Q@:@".as_ptr(),
            );
        }
        if class.responds_to(sel!(applicationShouldTerminate:)) {
            Ok(())
        } else {
            Err("cannot answer the system's quit question")
        }
    }

    extern "C-unwind" fn should_terminate(_: *mut AnyObject, _: Sel, _: *mut AnyObject) -> usize {
        let running = RUNNING.with_borrow(Clone::clone);
        match running {
            Some((group, cx)) if !super::allowed(&group, &cx) => CANCEL,
            _ => NOW,
        }
    }
}
