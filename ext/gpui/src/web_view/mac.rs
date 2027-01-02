//! WebKit calls back while GPUI may be borrowed, so every callback is delivered later
//! through the application's executor.
use super::{
    Action, Ask, Config, Content, Context, Cookie, SameSite, Shown, Source, View, WindowGroup,
    depth::readable, json, loadable, scheme,
};
use crate::bridge;
use block2::{Block, RcBlock};
use gpui::{
    AnyWindowHandle, App, AsyncApp, Global, NativeView, PathPromptOptions, PromptLevel, Window,
};
use magnus::prelude::*;
use objc2::{
    DefinedClass, MainThreadMarker, MainThreadOnly, class, define_class, msg_send,
    rc::{Allocated, Retained},
    runtime::{AnyObject, Bool, NSObject, NSObjectProtocol},
    sel,
};
use objc2_foundation::{
    NSArray, NSData, NSDate, NSDictionary, NSError, NSHTTPCookie, NSHTTPCookieDomain,
    NSHTTPCookieExpires, NSHTTPCookieName, NSHTTPCookiePath, NSHTTPCookieSameSiteLax,
    NSHTTPCookieSameSitePolicy, NSHTTPCookieSameSiteStrict, NSHTTPCookieSecure, NSHTTPCookieValue,
    NSMutableDictionary, NSString, NSURL, NSUUID,
};
use serde_json::Value;
use std::{
    cell::{Cell, RefCell},
    collections::HashMap,
    path::PathBuf,
    ptr::NonNull,
};

#[link(name = "WebKit", kind = "framework")]
unsafe extern "C" {}

const MAX_MESSAGE: usize = 1_048_576;
const CHANNEL: &str = "gpui";
const OBSERVED: [&str; 6] = [
    "URL",
    "title",
    "loading",
    "estimatedProgress",
    "canGoBack",
    "canGoForward",
];

struct Pages {
    group: WindowGroup,
    open: HashMap<(u64, u64), Page>,
}

impl Global for Pages {}

struct Page {
    web: Retained<AnyObject>,
    host: Retained<Host>,
    view: NativeView,
    shown: u64,
}

impl Drop for Page {
    fn drop(&mut self) {
        self.host.ivars().closed.set(true);
        // SAFETY: These observers and delegates were set in `open`. WebKit holds the
        // delegates weakly, but key-value observers must leave before the view does.
        unsafe {
            for key in OBSERVED {
                let _: () = msg_send![&*self.web, removeObserver: &*self.host, forKeyPath: &*NSString::from_str(key)];
            }
            let none: *const AnyObject = std::ptr::null();
            let _: () = msg_send![&*self.web, setNavigationDelegate: none];
            let _: () = msg_send![&*self.web, setUIDelegate: none];
            let config: Retained<AnyObject> = msg_send![&*self.web, configuration];
            let content: Retained<AnyObject> = msg_send![&*config, userContentController];
            let _: () = msg_send![&*content, removeScriptMessageHandlerForName: &*NSString::from_str(CHANNEL)];
            let _: () = msg_send![&*self.web, stopLoading];
        }
    }
}

struct Facts {
    route: u64,
    page: u64,
    policy: bool,
    group: WindowGroup,
    window: AnyWindowHandle,
    app: AsyncApp,
    /// Addresses the application itself asked for, oldest first. They need no question.
    expected: RefCell<Vec<String>>,
    error: RefCell<Option<String>>,
    reporting: Cell<bool>,
    /// Results already on their way must not reach Ruby after the page closed.
    closed: Cell<bool>,
}

impl Facts {
    /// A newer request replaces the ones before it, so they leave together.
    fn take_expected(&self, url: &str) -> bool {
        let mut expected = self.expected.borrow_mut();
        let found = expected.iter().position(|address| address == url);
        if let Some(index) = found {
            expected.drain(..=index);
        }
        found.is_some()
    }
}

/// Runs its closure exactly once, with nothing when it is dropped unanswered. WebKit
/// raises an exception for a completion handler that is never called.
struct Answer<T>(Option<Box<dyn FnOnce(Option<T>)>>);

impl<T> Answer<T> {
    fn new(send: impl FnOnce(Option<T>) + 'static) -> Self {
        Self(Some(Box::new(send)))
    }

    fn give(mut self, value: T) {
        if let Some(send) = self.0.take() {
            send(Some(value));
        }
    }
}

impl<T> Drop for Answer<T> {
    fn drop(&mut self) {
        if let Some(send) = self.0.take() {
            send(None);
        }
    }
}

define_class!(
    // SAFETY: NSObject has no subclassing requirements and Host does not implement Drop.
    #[unsafe(super(NSObject))]
    #[thread_kind = MainThreadOnly]
    #[ivars = Facts]
    struct Host;

    unsafe impl NSObjectProtocol for Host {}

    impl Host {
        #[unsafe(method(observeValueForKeyPath:ofObject:change:context:))]
        fn observed(&self, _: *mut AnyObject, web: &AnyObject, _: *mut AnyObject, _: *mut std::ffi::c_void) {
            self.report(web);
        }

        #[unsafe(method(webView:decidePolicyForNavigationAction:decisionHandler:))]
        fn decide(&self, _: &AnyObject, action: &AnyObject, done: &Block<dyn Fn(isize)>) {
            let done = done.copy();
            let answer = Answer::new(move |allowed: Option<bool>| done.call((isize::from(allowed == Some(true)),)));
            let Some(url) = request_url(action) else {
                return;
            };
            if !matches!(scheme(&url).as_deref(), Some("http" | "https" | "about" | "blob" | "data")) {
                return;
            }
            // SAFETY: WKNavigationAction.targetFrame is nil for a new window.
            let main = unsafe {
                let frame: Option<Retained<AnyObject>> = msg_send![action, targetFrame];
                frame.is_some_and(|frame| msg_send![&*frame, isMainFrame])
            };
            if !main {
                return answer.give(true);
            }
            let facts = self.ivars();
            let expected = facts.take_expected(&plain(&url));
            if expected || !facts.policy {
                return answer.give(true);
            }
            let (route, page, group) = (facts.route, facts.page, facts.group.clone());
            // SAFETY: self is a live Objective-C object.
            let host = unsafe { Retained::retain(std::ptr::from_ref(self).cast_mut()) };
            facts.app.spawn(async move |cx| {
                let allowed = cx.update(|cx| {
                    if group.failed() || host.is_none_or(|host| host.ivars().closed.get()) {
                        return false;
                    }
                    let result = bridge().and_then(|module| {
                        module
                            .funcall::<_, _, bool>("dispatch_web_navigate", (route, page, url))
                            .map_err(|e| e.to_string())
                    });
                    match result {
                        Ok(allowed) => {
                            group.wake(cx);
                            allowed
                        }
                        Err(message) => {
                            group.fail(message, cx);
                            false
                        }
                    }
                });
                answer.give(allowed);
            }).detach();
        }

        #[unsafe(method(webView:didStartProvisionalNavigation:))]
        fn started(&self, web: &AnyObject, _: *mut AnyObject) {
            self.ivars().error.take();
            self.report(web);
        }

        #[unsafe(method(webView:didFinishNavigation:))]
        fn finished(&self, web: &AnyObject, _: *mut AnyObject) {
            // on_load reads the status, so send it first.
            self.send("status", self.status(web));
            self.send("load", Value::Null);
        }

        #[unsafe(method(webView:didFailProvisionalNavigation:withError:))]
        fn unreachable(&self, web: &AnyObject, _: *mut AnyObject, error: &NSError) {
            self.failed(web, error);
        }

        #[unsafe(method(webView:didFailNavigation:withError:))]
        fn interrupted(&self, web: &AnyObject, _: *mut AnyObject, error: &NSError) {
            self.failed(web, error);
        }

        #[unsafe(method(webViewWebContentProcessDidTerminate:))]
        fn crashed(&self, web: &AnyObject) {
            self.ivars().error.replace(Some("the page process ended".into()));
            self.report(web);
        }

        // A link for a new window opens in this page, through the same policy.
        #[unsafe(method_id(webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:))]
        fn new_window(&self, web: &AnyObject, _: &AnyObject, action: &AnyObject, _: &AnyObject) -> Option<Retained<AnyObject>> {
            if request_url(action).is_some_and(|url| loadable(&url)) {
                // SAFETY: WKNavigationAction.request is an NSURLRequest.
                unsafe {
                    let request: Retained<AnyObject> = msg_send![action, request];
                    let _: *mut AnyObject = msg_send![web, loadRequest: &*request];
                }
            }
            None
        }

        #[unsafe(method(webView:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:))]
        fn alert(&self, _: &AnyObject, message: &NSString, frame: &AnyObject, done: &Block<dyn Fn()>) {
            let done = done.copy();
            self.ask(message, frame, &["OK"], Answer::new(move |_| done.call(())));
        }

        #[unsafe(method(webView:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:))]
        fn confirm(&self, _: &AnyObject, message: &NSString, frame: &AnyObject, done: &Block<dyn Fn(Bool)>) {
            let done = done.copy();
            let answer = Answer::new(move |choice| done.call((Bool::new(choice == Some(0)),)));
            self.ask(message, frame, &["OK", "Cancel"], answer);
        }

        #[unsafe(method(webView:runOpenPanelWithParameters:initiatedByFrame:completionHandler:))]
        fn choose(&self, _: &AnyObject, options: &AnyObject, _: &AnyObject, done: &Block<dyn Fn(*mut NSArray<NSURL>)>) {
            let done = done.copy();
            let answer = Answer::new(move |paths: Option<Vec<PathBuf>>| {
                let urls = paths.map(|paths| {
                    let urls: Vec<_> = paths.iter().filter_map(NSURL::from_file_path).collect();
                    NSArray::from_retained_slice(&urls)
                });
                done.call((urls.as_deref().map_or(std::ptr::null_mut(), |urls| std::ptr::from_ref(urls).cast_mut()),));
            });
            // SAFETY: Both are BOOL properties of WKOpenPanelParameters.
            let (multiple, directories) = unsafe {
                (msg_send![options, allowsMultipleSelection], msg_send![options, allowsDirectories])
            };
            self.ivars().app.spawn(async move |cx| {
                let chosen = cx.update(|cx| cx.prompt_for_paths(PathPromptOptions {
                    files: true,
                    directories,
                    multiple,
                    prompt: None,
                })).await;
                if let Ok(Ok(Some(paths))) = chosen {
                    answer.give(paths);
                }
            }).detach();
        }

        #[unsafe(method(webView:requestMediaCapturePermissionForOrigin:initiatedByFrame:type:decisionHandler:))]
        fn capture(&self, _: &AnyObject, _: &AnyObject, _: &AnyObject, _: isize, done: &Block<dyn Fn(isize)>) {
            const DENY: isize = 2;
            done.call((DENY,));
        }

        #[unsafe(method(userContentController:didReceiveScriptMessage:))]
        fn message(&self, _: &AnyObject, message: &AnyObject) {
            // SAFETY: WKScriptMessage has a frame and a property-list body.
            let body: Option<Retained<AnyObject>> = unsafe {
                let frame: Retained<AnyObject> = msg_send![message, frameInfo];
                let main: bool = msg_send![&*frame, isMainFrame];
                if main { msg_send![message, body] } else { return }
            };
            if let Some(value) = to_json(body.as_deref()) {
                self.send("message", value);
            }
        }
    }
);

impl Host {
    /// Several properties change together, so report them once, a moment later.
    fn report(&self, web: &AnyObject) {
        if self.ivars().reporting.replace(true) {
            return;
        }
        // SAFETY: Both are live Objective-C objects.
        let (host, web) = unsafe {
            (
                Retained::retain(std::ptr::from_ref(self).cast_mut()),
                Retained::retain(std::ptr::from_ref(web).cast_mut()),
            )
        };
        let (Some(host), Some(web)) = (host, web) else {
            return;
        };
        let facts = self.ivars();
        facts
            .app
            .spawn(async move |_| {
                host.ivars().reporting.set(false);
                host.send("status", host.status(&web));
            })
            .detach();
    }

    fn status(&self, web: &AnyObject) -> Value {
        // SAFETY: These are WKWebView properties of the named types.
        unsafe {
            let url: Option<Retained<NSURL>> = msg_send![web, URL];
            let title: Option<Retained<NSString>> = msg_send![web, title];
            let loading: bool = msg_send![web, isLoading];
            let progress: f64 = msg_send![web, estimatedProgress];
            let back: bool = msg_send![web, canGoBack];
            let forward: bool = msg_send![web, canGoForward];
            json!({
                "url": url.and_then(|url| url.absoluteString()).map(|url| url.to_string()),
                "title": title.map(|title| title.to_string()).unwrap_or_default(),
                "loading": loading,
                "progress": progress,
                "back": back,
                "forward": forward,
                "error": *self.ivars().error.borrow(),
            })
        }
    }

    fn send(&self, kind: &'static str, value: Value) {
        // SAFETY: self is a live Objective-C object.
        let Some(host) = (unsafe { Retained::retain(std::ptr::from_ref(self).cast_mut()) }) else {
            return;
        };
        self.ivars()
            .app
            .spawn(async move |cx| {
                cx.update(|cx| {
                    let facts = host.ivars();
                    if !facts.closed.get() {
                        deliver((facts.route, facts.page), kind, &value, &facts.group, cx);
                    }
                });
            })
            .detach();
    }

    fn failed(&self, web: &AnyObject, error: &NSError) {
        // Leaving for another page and a refused or downloaded address are not failures.
        let domain = error.domain().to_string();
        let harmless = matches!(
            (domain.as_str(), error.code()),
            ("NSURLErrorDomain", -999) | ("WebKitErrorDomain", 102)
        );
        if !harmless {
            self.ivars()
                .error
                .replace(Some(error.localizedDescription().to_string()));
        }
        self.report(web);
    }

    fn ask(
        &self,
        message: &NSString,
        frame: &AnyObject,
        answers: &'static [&'static str],
        answer: Answer<usize>,
    ) {
        // SAFETY: WKFrameInfo.securityOrigin has a string host.
        let host = unsafe {
            let origin: Retained<AnyObject> = msg_send![frame, securityOrigin];
            let host: Retained<NSString> = msg_send![&*origin, host];
            host.to_string()
        };
        let title = if host.is_empty() {
            "The page says".to_string()
        } else {
            format!("{host} says")
        };
        let (message, window) = (message.to_string(), self.ivars().window);
        self.ivars()
            .app
            .spawn(async move |cx| {
                let choice = cx.update(|cx| {
                    window.update(cx, |_, window, cx| {
                        window.prompt(PromptLevel::Info, &title, Some(&message), answers, cx)
                    })
                });
                if let Ok(choice) = choice
                    && let Ok(index) = choice.await
                {
                    answer.give(index);
                }
            })
            .detach();
    }
}

fn deliver(
    (route, page): (u64, u64),
    kind: &str,
    value: &Value,
    group: &WindowGroup,
    cx: &mut App,
) {
    if group.failed() {
        return;
    }
    match bridge().and_then(|module| {
        module
            .funcall::<_, _, bool>("dispatch_web_event", (route, page, kind, value.to_string()))
            .map_err(|e| e.to_string())
    }) {
        Ok(true) => group.wake(cx),
        Ok(false) => {}
        Err(message) => group.fail(message, cx),
    }
}

/// WebKit reports addresses in the form of the URL Standard, whatever was typed.
fn plain(url: &str) -> String {
    url::Url::parse(url).map_or_else(|_| url.into(), Into::into)
}

fn request_url(action: &AnyObject) -> Option<String> {
    // SAFETY: WKNavigationAction.request is an NSURLRequest, whose URL may be nil.
    unsafe {
        let request: Retained<AnyObject> = msg_send![action, request];
        let url: Option<Retained<NSURL>> = msg_send![&*request, URL];
        url?.absoluteString().map(|url| url.to_string())
    }
}

/// Nothing for values JSON cannot hold, such as dates and NaN, and for oversized ones.
fn to_json(value: Option<&AnyObject>) -> Option<Value> {
    let Some(value) = value else {
        return Some(Value::Null);
    };
    let list = NSArray::from_slice(&[value]);
    // SAFETY: The array is checked before it is serialized.
    let data: Option<Retained<NSData>> = unsafe {
        let valid: bool = msg_send![class!(NSJSONSerialization), isValidJSONObject: &*list];
        if !valid {
            return None;
        }
        let none: *mut *mut NSError = std::ptr::null_mut();
        msg_send![class!(NSJSONSerialization), dataWithJSONObject: &*list, options: 0usize, error: none]
    };
    let bytes = data?.to_vec();
    if bytes.len() > MAX_MESSAGE {
        return None;
    }
    match serde_json::from_slice(&bytes).ok()? {
        Value::Array(mut values) => values.pop().filter(readable),
        _ => None,
    }
}

pub(in super::super) fn start(group: WindowGroup, cx: &mut App) {
    cx.set_global(Pages {
        group,
        open: HashMap::new(),
    });
}

pub(in super::super) fn forget(route: u64, cx: &mut App) {
    if cx.has_global::<Pages>() {
        cx.global_mut::<Pages>()
            .open
            .retain(|(owner, _), _| *owner != route);
    }
}

pub(in super::super) fn act(route: u64, page: u64, action: Action, cx: &mut App) {
    let pages = cx.global_mut::<Pages>();
    if matches!(action, Action::Close) {
        let group = pages.group.clone();
        if pages.open.remove(&(route, page)).is_some() {
            cx.defer(move |cx| deliver((route, page), "status", &json!({}), &group, cx));
        }
        return;
    }
    let Some(page) = pages.open.get(&(route, page)) else {
        return;
    };
    // SAFETY: These WKWebView methods take no arguments; the first three return a navigation.
    unsafe {
        let _: *mut AnyObject = match action {
            Action::Back => msg_send![&*page.web, goBack],
            Action::Forward => msg_send![&*page.web, goForward],
            Action::Reload => msg_send![&*page.web, reload],
            Action::Stop | Action::Close => {
                let _: () = msg_send![&*page.web, stopLoading];
                return;
            }
        };
    }
}

/// The page, created on first use so cookies can be stored before anything is loaded.
fn page<'a>(
    id: u64,
    config: &Config,
    window: &mut Window,
    cx: &'a mut App,
) -> Result<&'a mut Page, String> {
    let key = (window.window_handle().window_id().as_u64(), id);
    if !cx
        .try_global::<Pages>()
        .ok_or("the application is not running")?
        .open
        .contains_key(&key)
    {
        let page = open(key, config, window, cx)?;
        cx.global_mut::<Pages>().open.insert(key, page);
    }
    cx.global_mut::<Pages>()
        .open
        .get_mut(&key)
        .ok_or_else(|| "the page closed".into())
}

fn open(
    (route, id): (u64, u64),
    config: &Config,
    window: &mut Window,
    cx: &mut App,
) -> Result<Page, String> {
    let main = MainThreadMarker::new().ok_or("AppKit requires the main thread")?;
    let store = data_store(config.profile.as_deref())?;
    let host = Host::alloc(main).set_ivars(Facts {
        route,
        page: id,
        policy: config.policy,
        group: cx.global::<Pages>().group.clone(),
        window: window.window_handle(),
        app: cx.to_async(),
        expected: RefCell::default(),
        error: RefCell::default(),
        reporting: Cell::default(),
        closed: Cell::default(),
    });
    // SAFETY: Selectors and types follow WebKit's headers. GPUI retains the unattached
    // view while the page lives, and Page::drop undoes the observers and delegates.
    unsafe {
        let host: Retained<Host> = msg_send![super(host), init];
        let settings: Retained<AnyObject> = msg_send![class!(WKWebViewConfiguration), new];
        let _: () = msg_send![&*settings, setWebsiteDataStore: &*store];
        let preferences: Retained<AnyObject> = msg_send![&*settings, preferences];
        let _: () = msg_send![&*preferences, setJavaScriptCanOpenWindowsAutomatically: false];
        if config.messages {
            let content: Retained<AnyObject> = msg_send![&*settings, userContentController];
            let _: () = msg_send![&*content, addScriptMessageHandler: &*host, name: &*NSString::from_str(CHANNEL)];
        }
        let allocated: Allocated<AnyObject> = msg_send![class!(WKWebView), alloc];
        let frame = objc2_foundation::NSRect::ZERO;
        let web: Retained<AnyObject> =
            msg_send![allocated, initWithFrame: frame, configuration: &*settings];
        let view = NativeView::new(NonNull::from(&*web).cast(), window, cx)
            .map_err(|err| err.to_string())?;
        let _: () = msg_send![&*web, setNavigationDelegate: &*host];
        let _: () = msg_send![&*web, setUIDelegate: &*host];
        let _: () = msg_send![&*web, setAllowsBackForwardNavigationGestures: true];
        for key in OBSERVED {
            let nothing: *mut std::ffi::c_void = std::ptr::null_mut();
            let _: () = msg_send![&*web, addObserver: &*host, forKeyPath: &*NSString::from_str(key), options: 0usize, context: nothing];
        }
        Ok(Page {
            web,
            host,
            view,
            shown: 0,
        })
    }
}

fn data_store(profile: Option<&str>) -> Result<Retained<AnyObject>, String> {
    let class = class!(WKWebsiteDataStore);
    let Some(profile) = profile else {
        // SAFETY: A class method without arguments.
        return Ok(unsafe { msg_send![class, nonPersistentDataStore] });
    };
    if !class.metaclass().responds_to(sel!(dataStoreForIdentifier:)) {
        return Err("web profiles need macOS 14".into());
    }
    let id = NSUUID::from_string(&NSString::from_str(profile)).ok_or("invalid web profile")?;
    // SAFETY: The selector exists and takes an NSUUID.
    Ok(unsafe { msg_send![class, dataStoreForIdentifier: &*id] })
}

pub(super) fn show(node: &Shown, window: &mut Window, cx: &mut App) -> Result<NativeView, String> {
    let page = page(node.id.get(), &node.config, window, cx)?;
    if let Some(source) = &node.source {
        page.open(source);
    }
    Ok(page.view.clone())
}

pub(in super::super) fn load(
    id: u64,
    config: &Config,
    source: &Source,
    window: &mut Window,
    cx: &mut App,
) {
    // When the page cannot be created, the frame that shows it says why.
    if let Ok(page) = page(id, config, window, cx) {
        page.open(source);
    }
}

impl Page {
    /// Frames repeat the last request, so act on each revision once.
    fn open(&mut self, source: &Source) {
        if source.revision <= self.shown {
            return;
        }
        self.shown = source.revision;
        if let Err(error) = self.request(&source.content) {
            self.host.ivars().error.replace(Some(error));
            self.host.report(&self.web);
        }
    }

    fn request(&self, content: &Content) -> Result<(), String> {
        let address = |text: &str| {
            NSURL::URLWithString(&NSString::from_str(text)).ok_or("the address is not valid")
        };
        let expected = &self.host.ivars().expected;
        // SAFETY: WKWebView loads an NSURLRequest, or a string with an optional base address.
        unsafe {
            let _: *mut AnyObject = match content {
                Content::Url(url) => {
                    let target = address(url)?;
                    expected.borrow_mut().push(plain(url));
                    let request: Retained<AnyObject> =
                        msg_send![class!(NSURLRequest), requestWithURL: &*target];
                    msg_send![&*self.web, loadRequest: &*request]
                }
                Content::Html { html, base_url } => {
                    let base = base_url.as_deref().map(address).transpose()?;
                    expected
                        .borrow_mut()
                        .push(plain(base_url.as_deref().unwrap_or("about:blank")));
                    msg_send![&*self.web, loadHTMLString: &*NSString::from_str(html), baseURL: base.as_deref()]
                }
            };
        }
        Ok(())
    }
}

pub(in super::super) fn ask(
    ticket: u64,
    id: u64,
    config: &Config,
    ask: Ask,
    window: &mut Window,
    cx: &mut Context<View>,
) {
    let (app, weak) = (cx.to_async(), cx.weak_entity());
    let reply = move |value: Value| {
        let weak = weak.clone();
        app.spawn(async move |cx| {
            cx.update(|cx| {
                if let Some(view) = weak.upgrade() {
                    view.update(cx, |view, cx| view.finish_reply(ticket, Ok(value), cx));
                }
            });
        })
        .detach();
    };
    let web = match page(id, config, window, cx) {
        Ok(page) => page.web.clone(),
        Err(reason) => return reply(ask.refused(&reason)),
    };
    // SAFETY: Selectors and block types follow WebKit's headers, and WebKit copies the blocks.
    unsafe {
        let settings: Retained<AnyObject> = msg_send![&*web, configuration];
        let store: Retained<AnyObject> = msg_send![&*settings, websiteDataStore];
        let jar: Retained<AnyObject> = msg_send![&*store, httpCookieStore];
        match ask {
            Ask::Cookies => {
                let done = RcBlock::new(move |cookies: NonNull<NSArray<NSHTTPCookie>>| {
                    let found: Vec<Cookie> = cookies.as_ref().iter().map(|c| read(&c)).collect();
                    reply(json!([found, null]));
                });
                let _: () = msg_send![&*jar, getAllCookies: &*done];
            }
            Ask::SetCookie(cookie) => {
                let Some(cookie) = build(&cookie) else {
                    return reply(json!("the system refused this cookie"));
                };
                let done = RcBlock::new(move || reply(Value::Null));
                let _: () = msg_send![&*jar, setCookie: &*cookie, completionHandler: &*done];
            }
            Ask::DeleteCookie(cookie) => {
                let Some(cookie) = build(&cookie) else {
                    return reply(json!("the system refused this cookie"));
                };
                let done = RcBlock::new(move || reply(Value::Null));
                let _: () = msg_send![&*jar, deleteCookie: &*cookie, completionHandler: &*done];
            }
            Ask::ClearData => {
                let kinds: Retained<AnyObject> =
                    msg_send![class!(WKWebsiteDataStore), allWebsiteDataTypes];
                let done = RcBlock::new(move || reply(Value::Null));
                let _: () = msg_send![&*store, removeDataOfTypes: &*kinds, modifiedSince: &*NSDate::distantPast(), completionHandler: &*done];
            }
            Ask::Script(script) => {
                let done = RcBlock::new(move |value: *mut AnyObject, error: *mut NSError| {
                    reply(match error.as_ref() {
                        Some(error) => json!([null, script_error(error)]),
                        None => match to_json(value.as_ref()) {
                            Some(value) => json!([value, null]),
                            None => json!([null, "the result is not a JSON value"]),
                        },
                    });
                });
                let _: () = msg_send![&*web, evaluateJavaScript: &*NSString::from_str(&script), completionHandler: &*done];
            }
        }
    }
}

fn script_error(error: &NSError) -> String {
    error
        .userInfo()
        .objectForKey(&NSString::from_str("WKJavaScriptExceptionMessage"))
        .and_then(|message| message.downcast::<NSString>().ok())
        .unwrap_or_else(|| error.localizedDescription())
        .to_string()
}

fn read(cookie: &NSHTTPCookie) -> Cookie {
    // SAFETY: The policy constants are immutable Foundation strings.
    let same_site = cookie.sameSitePolicy().and_then(|policy| unsafe {
        if &*policy == NSHTTPCookieSameSiteLax {
            Some(SameSite::Lax)
        } else if &*policy == NSHTTPCookieSameSiteStrict {
            Some(SameSite::Strict)
        } else {
            None
        }
    });
    Cookie {
        name: cookie.name().to_string(),
        value: cookie.value().to_string(),
        domain: cookie.domain().to_string(),
        path: cookie.path().to_string(),
        expires: cookie
            .expiresDate()
            .map(|date| date.timeIntervalSince1970()),
        secure: cookie.isSecure(),
        http_only: cookie.isHTTPOnly(),
        same_site,
    }
}

fn build(cookie: &Cookie) -> Option<Retained<NSHTTPCookie>> {
    let fields: Retained<NSMutableDictionary<NSString, AnyObject>> = NSMutableDictionary::new();
    let text = |key: &NSString, value: &str| {
        // SAFETY: NSString keys are copyable and the values are property-list strings.
        unsafe {
            let _: () = msg_send![&*fields, setObject: &*NSString::from_str(value), forKey: key];
        }
    };
    // SAFETY: The keys are immutable Foundation strings, and each value has the type
    // cookieWithProperties: documents for its key.
    let built = unsafe {
        text(NSHTTPCookieName, &cookie.name);
        text(NSHTTPCookieValue, &cookie.value);
        text(NSHTTPCookieDomain, &cookie.domain);
        text(NSHTTPCookiePath, &cookie.path);
        if cookie.secure {
            text(NSHTTPCookieSecure, "TRUE");
        }
        if cookie.http_only {
            // Foundation reads this key but does not publish a constant for it.
            text(&NSString::from_str("HttpOnly"), "TRUE");
        }
        match cookie.same_site {
            Some(SameSite::Lax) => text(
                NSHTTPCookieSameSitePolicy,
                &NSHTTPCookieSameSiteLax.to_string(),
            ),
            Some(SameSite::Strict) => text(
                NSHTTPCookieSameSitePolicy,
                &NSHTTPCookieSameSiteStrict.to_string(),
            ),
            None => {}
        }
        if let Some(expires) = cookie.expires {
            let date = NSDate::dateWithTimeIntervalSince1970(expires);
            let _: () = msg_send![&*fields, setObject: &*date, forKey: NSHTTPCookieExpires];
        }
        let fields: &NSDictionary<NSString, AnyObject> = &fields;
        NSHTTPCookie::cookieWithProperties(fields)
    }?;
    // Never store a cookie with less protection than was asked for.
    (built.isHTTPOnly() == cookie.http_only && built.isSecure() == cookie.secure).then_some(built)
}
