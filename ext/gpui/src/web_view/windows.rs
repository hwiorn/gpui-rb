//! WebView2 draws in a child window of its own process, above everything GPUI draws. Its
//! callbacks and window calls can arrive while GPUI is borrowed, so both run later, through
//! the application's executor. Only the question before a navigation must be answered at once.
mod runtime;

use super::{
    Action, Answer, Ask, Config, Content, Context, Cookie, SameSite, Shown, Source, View,
    WindowGroup, ask_navigate, deliver, depth::readable, json, loadable, plain, prompt_title,
    scheme, take_expected,
};
use crate::{NextControl, PreviousControl};
use gpui::{
    AnyWindowHandle, App, AsyncApp, Bounds, FocusHandle, Global, InteractiveElement, IntoElement,
    ParentElement, Pixels, PromptLevel, Styled, Subscription, Window, canvas, div,
};
use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use runtime::reason;
use serde_json::Value;
use std::{
    cell::{Cell, RefCell},
    collections::{HashMap, VecDeque},
    path::PathBuf,
    rc::{Rc, Weak},
    result::Result,
};
use webview2_com::{Microsoft::Web::WebView2::Win32::*, *};
use windows::{
    Win32::{
        Foundation::{HWND, RECT},
        UI::{
            Input::KeyboardAndMouse::{GetFocus, SetFocus},
            Shell::SHCreateMemStream,
            WindowsAndMessaging::{
                CreateWindowExW, DestroyWindow, IsChild, SW_HIDE, SWP_NOACTIVATE, SWP_NOZORDER,
                SWP_SHOWWINDOW, SetWindowPos, ShowWindow, WS_CHILD, WS_CLIPCHILDREN,
                WS_CLIPSIBLINGS, WS_EX_NOPARENTNOTIFY,
            },
        },
    },
    core::{BOOL, HSTRING, Interface, PCWSTR, PWSTR, w},
};

const MAX_MESSAGE: usize = 1_048_576;
const REFUSED: &str = "the system refused this cookie";
/// Gives pages the same channel as on the other systems, in the main frame only.
const CHANNEL: &str = "if (window === top) window.webkit = { messageHandlers: { gpui: { \
    postMessage: value => chrome.webview.postMessage(value) } } };";

type Key = (u64, u64);
type Job = Box<dyn FnOnce(Result<&Live, &str>)>;
type Outcome = windows::core::Result<()>;

struct Pages {
    group: WindowGroup,
    open: HashMap<Key, Page>,
    last: u64,
}

impl Global for Pages {}

struct Page {
    core: Rc<Core>,
    shown: u64,
}

impl Drop for Page {
    fn drop(&mut self) {
        self.core.close();
    }
}

/// The parts of a running page.
#[derive(Clone)]
struct Live {
    environment: ICoreWebView2Environment,
    controller: ICoreWebView2Controller,
    web: ICoreWebView2_21,
    profile: ICoreWebView2Profile8,
    /// Cuts the page where its parent element ends.
    frame: HWND,
}

enum State {
    Starting,
    Open(Live),
    Failed(String),
}

#[derive(Clone, Copy, PartialEq)]
struct Place {
    visible: RECT,
    page: RECT,
}

struct Core {
    key: Key,
    policy: bool,
    private: bool,
    group: WindowGroup,
    window: AnyWindowHandle,
    parent: HWND,
    app: AsyncApp,
    focus: FocusHandle,
    state: RefCell<State>,
    jobs: RefCell<VecDeque<Job>>,
    working: Cell<bool>,
    place: Cell<Option<Place>>,
    /// Whether the page has the keyboard.
    focused: Cell<bool>,
    /// Addresses the application itself asked for, oldest first. They need no question.
    expected: RefCell<Vec<String>>,
    /// HTML of the application, which WebView2 loads from a data address.
    own_html: Cell<bool>,
    /// HTML of the application that answers the next request for its base address.
    served: RefCell<Option<(String, String)>>,
    navigation: Cell<u64>,
    loading: Cell<bool>,
    progress: Cell<f64>,
    error: RefCell<Option<String>>,
    /// The address of the last navigation, and whether it failed.
    address: RefCell<String>,
    failed: Cell<bool>,
    reporting: Cell<bool>,
    /// Results already on their way must not reach Ruby after the page closed.
    closed: Cell<bool>,
}

pub fn start(group: WindowGroup, cx: &mut App) {
    cx.set_global(Pages {
        group,
        open: HashMap::new(),
        last: 0,
    });
}

pub fn forget(route: u64, cx: &mut App) {
    if cx.has_global::<Pages>() {
        cx.global_mut::<Pages>()
            .open
            .retain(|(owner, _), _| *owner != route);
    }
}

/// The page, created on first use so cookies can be stored before anything is loaded.
fn page<'a>(
    id: u64,
    config: &Config,
    window: &mut Window,
    cx: &'a mut App,
) -> Result<&'a mut Page, String> {
    let key = (Window::window_handle(window).window_id().as_u64(), id);
    if !cx
        .try_global::<Pages>()
        .ok_or("the application is not running")?
        .open
        .contains_key(&key)
    {
        let core = open(key, config, window, cx)?;
        cx.global_mut::<Pages>()
            .open
            .insert(key, Page { core, shown: 0 });
    }
    cx.global_mut::<Pages>()
        .open
        .get_mut(&key)
        .ok_or_else(|| "the page closed".into())
}

fn open(key: Key, config: &Config, window: &Window, cx: &mut App) -> Result<Rc<Core>, String> {
    let RawWindowHandle::Win32(handle) = HasWindowHandle::window_handle(window)
        .map_err(|error| error.to_string())?
        .as_raw()
    else {
        return Err("web views need a Win32 window".into());
    };
    let focus = cx.focus_handle();
    let app = cx.to_async();
    let pages = cx.global_mut::<Pages>();
    pages.last += 1;
    // Applications share the browser, and with it every profile of the same name.
    let profile = config
        .profile
        .clone()
        .unwrap_or_else(|| format!("private-{}-{}", std::process::id(), pages.last));
    let core = Rc::new(Core {
        key,
        policy: config.policy,
        private: config.profile.is_none(),
        group: pages.group.clone(),
        window: Window::window_handle(window),
        parent: HWND(handle.hwnd.get() as *mut _),
        app,
        focus,
        state: RefCell::new(State::Starting),
        jobs: RefCell::default(),
        working: Cell::default(),
        place: Cell::default(),
        focused: Cell::default(),
        expected: RefCell::default(),
        own_html: Cell::default(),
        served: RefCell::default(),
        navigation: Cell::default(),
        loading: Cell::default(),
        progress: Cell::default(),
        error: RefCell::default(),
        address: RefCell::default(),
        failed: Cell::default(),
        reporting: Cell::default(),
        closed: Cell::default(),
    });
    let (weak, messages) = (Rc::downgrade(&core), config.messages);
    core.app
        .spawn(async move |_| {
            if let Some(core) = weak.upgrade()
                && !core.closed.get()
                && let Err(error) = core.begin(profile, messages)
            {
                core.fail(error);
            }
        })
        .detach();
    Ok(core)
}

/// Opens a new request. After a failure it starts the page again.
fn open_source<'a>(
    id: u64,
    config: &Config,
    source: &Source,
    window: &mut Window,
    cx: &'a mut App,
) -> Result<&'a mut Page, String> {
    let old = page(id, config, window, cx)?;
    if source.revision > old.shown && matches!(*old.core.state.borrow(), State::Failed(_)) {
        let key = old.core.key;
        cx.global_mut::<Pages>().open.remove(&key);
    }
    let page = page(id, config, window, cx)?;
    page.open(source);
    Ok(page)
}

pub fn show(node: &Shown, window: &mut Window, cx: &mut App) -> Result<impl IntoElement, String> {
    let page = match &node.source {
        Some(source) => open_source(node.id.get(), &node.config, source, window, cx)?,
        None => page(node.id.get(), &node.config, window, cx)?,
    };
    let core = page.core.clone();
    if let State::Failed(reason) = &*core.state.borrow() {
        return Err(reason.clone());
    }
    // This state leaves with the last frame that shows the page, and then hides it.
    let on_screen = window.use_keyed_state(("gpui-web-view", node.id.get()), cx, {
        let core = core.clone();
        |window, cx| OnScreen::new(core, window, cx)
    });
    if !Rc::ptr_eq(&on_screen.read(cx).core, &core) {
        on_screen.update(cx, |state, cx| {
            *state = OnScreen::new(core.clone(), window, cx);
        });
    }
    let focus = core.focus.clone();
    let placed = canvas(
        move |bounds, window, _| {
            core.put(Some(Place::new(
                bounds,
                window.content_mask().bounds,
                window.scale_factor(),
            )));
        },
        |_, (), _, _| {},
    );
    Ok(div()
        .size_full()
        .track_focus(&focus)
        .child(placed.size_full()))
}

pub fn load(id: u64, config: &Config, source: &Source, window: &mut Window, cx: &mut App) {
    // When the page cannot be created, the frame that shows it says why.
    let _ = open_source(id, config, source, window, cx);
}

pub fn act(route: u64, page: u64, action: Action, cx: &mut App) {
    let key = (route, page);
    let pages = cx.global_mut::<Pages>();
    if matches!(action, Action::Close) {
        let group = pages.group.clone();
        if pages.open.remove(&key).is_some() {
            cx.defer(move |cx| deliver(key, "status", &json!({}), &group, cx));
        }
        return;
    }
    let Some(page) = pages.open.get(&key) else {
        return;
    };
    let weak = Rc::downgrade(&page.core);
    page.core.run(move |live| {
        let (Ok(live), Some(core)) = (live, weak.upgrade()) else {
            return;
        };
        // The application may try an address that failed again.
        if !matches!(action, Action::Stop) {
            core.failed.set(false);
        }
        // SAFETY: These calls have no conditions. They fail only when the browser ended,
        // which ProcessFailed reports.
        let _ = unsafe {
            match action {
                Action::Back => live.web.GoBack(),
                Action::Forward => live.web.GoForward(),
                Action::Reload => live.web.Reload(),
                Action::Stop | Action::Close => live.web.Stop(),
            }
        };
    });
}

pub fn ask(
    ticket: u64,
    id: u64,
    config: &Config,
    ask: Ask,
    window: &mut Window,
    cx: &mut Context<View>,
) {
    let (app, weak) = (cx.to_async(), cx.weak_entity());
    let closed = ask.refused("the page closed");
    let answer = Answer::new(move |value: Option<Value>| {
        let value = value.unwrap_or(closed);
        app.spawn(async move |cx| {
            cx.update(|cx| {
                if let Some(view) = weak.upgrade() {
                    view.update(cx, |view, cx| view.finish_reply(ticket, Ok(value), cx));
                }
            });
        })
        .detach();
    });
    match page(id, config, window, cx) {
        Ok(page) => page.core.run(move |live| match live {
            Ok(live) => live.answer(ask, answer),
            Err(reason) => answer.give(ask.refused(reason)),
        }),
        Err(reason) => answer.give(ask.refused(&reason)),
    }
}

impl Page {
    /// Frames repeat the last request, so act on each revision once.
    fn open(&mut self, source: &Source) {
        if source.revision <= self.shown {
            return;
        }
        self.shown = source.revision;
        let content = source.content.clone();
        let weak = Rc::downgrade(&self.core);
        self.core.run(move |live| {
            if let (Ok(live), Some(core)) = (live, weak.upgrade())
                && let Err(error) = core.request(live, content)
            {
                core.error.replace(Some(reason(&error)));
                core.report();
            }
        });
    }
}

/// Exists while a frame shows the page.
struct OnScreen {
    core: Rc<Core>,
    _changes: [Subscription; 3],
}

impl OnScreen {
    fn new(core: Rc<Core>, window: &mut Window, cx: &mut Context<Self>) -> Self {
        let gained = cx.on_focus(&core.focus, window, |screen, _, _| {
            let weak = Rc::downgrade(&screen.core);
            screen.core.run(move |live| {
                if let (Ok(live), Some(core)) = (live, weak.upgrade())
                    && !core.focused.get()
                {
                    eprintln!("TRACE move focus");
                    // SAFETY: No conditions. A hidden page refuses, and stays without it.
                    let _ = unsafe {
                        live.controller
                            .MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC)
                    };
                }
            });
        });
        let lost = cx.on_blur(&core.focus, window, |screen, _, _| {
            let weak = Rc::downgrade(&screen.core);
            screen.core.run(move |_| {
                if let Some(core) = weak.upgrade()
                    && core.focused.get()
                {
                    core.return_keyboard();
                }
            });
        });
        // Lists and input methods of the page open where it believes the window is.
        let moved = cx.observe_window_bounds(window, |screen, _, _| {
            screen.core.run(|live| {
                if let Ok(live) = live {
                    // SAFETY: No conditions. It fails only when the browser ended.
                    let _ = unsafe { live.controller.NotifyParentWindowPositionChanged() };
                }
            });
        });
        Self {
            core,
            _changes: [gained, lost, moved],
        }
    }
}

impl Drop for OnScreen {
    fn drop(&mut self) {
        self.core.put(None);
    }
}

impl Place {
    fn new(bounds: Bounds<Pixels>, mask: Bounds<Pixels>, scale: f32) -> Self {
        let pixels = |bounds: Bounds<Pixels>| {
            let [left, top, right, bottom] =
                [bounds.left(), bounds.top(), bounds.right(), bounds.bottom()]
                    .map(|side| (f32::from(side) * scale).round() as i32);
            RECT {
                left,
                top,
                right,
                bottom,
            }
        };
        let visible = pixels(bounds.intersect(&mask));
        let page = pixels(bounds);
        Self {
            visible,
            page: RECT {
                left: page.left - visible.left,
                top: page.top - visible.top,
                right: page.right - visible.left,
                bottom: page.bottom - visible.top,
            },
        }
    }

    fn seen(&self) -> bool {
        self.visible.right > self.visible.left && self.visible.bottom > self.visible.top
    }

    fn apply(place: Option<Self>, live: &Live) -> Outcome {
        let shown = place.filter(Self::seen);
        // SAFETY: The frame is a window of this thread that lives as long as the page.
        unsafe {
            let Some(Self { visible, page }) = shown else {
                let _ = ShowWindow(live.frame, SW_HIDE);
                return live.controller.SetIsVisible(false);
            };
            live.controller.SetBounds(page)?;
            SetWindowPos(
                live.frame,
                None,
                visible.left,
                visible.top,
                visible.right - visible.left,
                visible.bottom - visible.top,
                SWP_NOACTIVATE | SWP_NOZORDER | SWP_SHOWWINDOW,
            )?;
            live.controller.SetIsVisible(true)
        }
    }
}

impl Core {
    /// Jobs wait for the page to start and then run in order.
    fn run(self: &Rc<Self>, job: impl FnOnce(Result<&Live, &str>) + 'static) {
        if !self.closed.get() {
            self.jobs.borrow_mut().push_back(Box::new(job));
            self.work();
        }
    }

    fn work(self: &Rc<Self>) {
        if matches!(*self.state.borrow(), State::Starting) || self.working.replace(true) {
            return;
        }
        let core = self.clone();
        self.app
            .spawn(async move |_| {
                core.working.set(false);
                loop {
                    let Some(job) = core.jobs.borrow_mut().pop_front() else {
                        break;
                    };
                    let live = match &*core.state.borrow() {
                        State::Open(live) => Ok(live.clone()),
                        State::Failed(reason) => Err(reason.clone()),
                        State::Starting => break,
                    };
                    job(live.as_ref().map_err(String::as_str));
                }
            })
            .detach();
    }

    fn close(&self) {
        self.closed.set(true);
        self.jobs.take();
        if let State::Open(live) = self.state.replace(State::Failed("the page closed".into())) {
            self.give_up_keyboard(&live);
            live.close(self.private);
        }
    }

    /// Frames say what went wrong, so draw one.
    fn fail(self: &Rc<Self>, error: String) {
        self.loading.set(false);
        self.error.replace(Some(error.clone()));
        if let State::Open(live) = self.state.replace(State::Failed(error)) {
            self.give_up_keyboard(&live);
            live.close(self.private);
        }
        self.report();
        self.work();
        let window = self.window;
        self.app
            .spawn(async move |cx| {
                // The window may have closed, and then nobody needs to know.
                let _ = window.update(cx, |_, window, _| window.refresh());
            })
            .detach();
    }

    fn begin(self: &Rc<Self>, profile: String, messages: bool) -> Result<(), String> {
        let data = std::env::var_os("LOCALAPPDATA")
            .map(PathBuf::from)
            .filter(|path| path.is_absolute())
            .ok_or("web views need the LOCALAPPDATA directory")?
            .join("gpui-rb")
            .join("web");
        if self.private {
            let data = data.clone();
            self.app
                .background_executor()
                .spawn(async move { runtime::sweep(&data) })
                .detach();
        }
        let weak = Rc::downgrade(self);
        runtime::create(&data, move |environment| {
            let Some(core) = weak.upgrade().filter(|core| !core.closed.get()) else {
                return;
            };
            let started = environment.and_then(|environment| {
                core.control(environment, &profile, messages)
                    .map_err(|error| reason(&error))
            });
            if let Err(error) = started {
                core.fail(error);
            }
        })
    }

    fn control(
        self: &Rc<Self>,
        environment: ICoreWebView2Environment,
        profile: &str,
        messages: bool,
    ) -> Outcome {
        // SAFETY: The parent is the window of this page, which is still open. The frame is
        // destroyed with the page, or by Windows together with its parent.
        unsafe {
            let maker: ICoreWebView2Environment10 = environment.cast()?;
            let options = maker.CreateCoreWebView2ControllerOptions()?;
            options.SetProfileName(&HSTRING::from(profile))?;
            options.SetIsInPrivateModeEnabled(self.private)?;
            let frame = CreateWindowExW(
                WS_EX_NOPARENTNOTIFY,
                w!("STATIC"),
                None,
                WS_CHILD | WS_CLIPCHILDREN | WS_CLIPSIBLINGS,
                0,
                0,
                1,
                1,
                Some(self.parent),
                None,
                None,
                None,
            )?;
            let weak = Rc::downgrade(self);
            let done = CreateCoreWebView2ControllerCompletedHandler::create(Box::new(
                move |result, controller| {
                    let core = weak.upgrade().filter(|core| !core.closed.get());
                    let started = result
                        .and_then(|()| {
                            controller.ok_or_else(|| windows::Win32::Foundation::E_FAIL.into())
                        })
                        .and_then(|controller| match &core {
                            Some(core) => core.attach(environment, controller, frame, messages),
                            None => controller.Close(),
                        });
                    if core.is_none() || started.is_err() {
                        let _ = DestroyWindow(frame);
                    }
                    if let (Some(core), Err(error)) = (core, started) {
                        core.fail(reason(&error));
                    }
                    Ok(())
                },
            ));
            maker
                .CreateCoreWebView2ControllerWithOptions(frame, &options, &done)
                .inspect_err(|_| {
                    let _ = DestroyWindow(frame);
                })
        }
    }

    fn attach(
        self: &Rc<Self>,
        environment: ICoreWebView2Environment,
        controller: ICoreWebView2Controller,
        frame: HWND,
        messages: bool,
    ) -> Outcome {
        // SAFETY: The interfaces belong to this thread. The settings have no conditions.
        let live = unsafe {
            let web: ICoreWebView2_21 = controller.CoreWebView2()?.cast()?;
            let settings: ICoreWebView2Settings3 = web.Settings()?.cast()?;
            settings.SetIsWebMessageEnabled(messages)?;
            settings.SetAreHostObjectsAllowed(false)?;
            settings.SetAreDefaultScriptDialogsEnabled(false)?;
            settings.SetAreDevToolsEnabled(false)?;
            settings.SetIsStatusBarEnabled(false)?;
            settings.SetIsBuiltInErrorPageEnabled(false)?;
            settings.SetAreBrowserAcceleratorKeysEnabled(false)?;
            let profile = web.Profile()?.cast()?;
            Live {
                environment,
                controller,
                web,
                profile,
                frame,
            }
        };
        self.listen(&live, messages)?;
        if !messages {
            return self.ready(live);
        }
        // A page that loads before the script is registered would miss the channel.
        let (weak, web, private) = (Rc::downgrade(self), live.web.clone(), self.private);
        let done = AddScriptToExecuteOnDocumentCreatedCompletedHandler::create(Box::new(
            move |result, _| {
                let Some(core) = alive(&weak) else {
                    live.close(private);
                    return Ok(());
                };
                if let Err(error) = result.and_then(|()| core.ready(live.clone())) {
                    live.close(private);
                    core.fail(reason(&error));
                }
                Ok(())
            },
        ));
        // SAFETY: The call copies the script and keeps its own reference to the handler.
        unsafe { web.AddScriptToExecuteOnDocumentCreated(&HSTRING::from(CHANNEL), &done) }
    }

    fn ready(self: &Rc<Self>, live: Live) -> Outcome {
        // The browser can end while the page starts.
        if !matches!(*self.state.borrow(), State::Starting) {
            live.close(self.private);
            return Ok(());
        }
        Place::apply(self.place.get(), &live)?;
        self.state.replace(State::Open(live));
        self.work();
        Ok(())
    }

    fn listen(self: &Rc<Self>, live: &Live, messages: bool) -> Outcome {
        let Live {
            controller, web, ..
        } = live;
        let mut token = 0;
        let weak = || Rc::downgrade(self);
        // SAFETY: WebView2 keeps its own reference to each handler until the page closes. The
        // handlers run on this thread and hold the page weakly.
        unsafe {
            web.add_NavigationStarting(
                &NavigationStartingEventHandler::create(Box::new({
                    let weak = weak();
                    move |_, args| {
                        let Some(args) = args else { return Ok(()) };
                        let allowed = alive(&weak).is_some_and(|core| core.starting(&args));
                        args.SetCancel(!allowed)
                    }
                })),
                &mut token,
            )?;
            web.add_FrameNavigationStarting(
                &NavigationStartingEventHandler::create(Box::new(|_, args| {
                    let Some(args) = args else { return Ok(()) };
                    args.SetCancel(!known(&text(|out| args.Uri(out))))
                })),
                &mut token,
            )?;
            web.add_LaunchingExternalUriScheme(
                &LaunchingExternalUriSchemeEventHandler::create(Box::new(|_, args| match args {
                    Some(args) => args.SetCancel(true),
                    None => Ok(()),
                })),
                &mut token,
            )?;
            web.add_ContentLoading(
                &ContentLoadingEventHandler::create(Box::new({
                    let weak = weak();
                    move |_, _| {
                        if let Some(core) = alive(&weak) {
                            core.advance(0.5);
                        }
                        Ok(())
                    }
                })),
                &mut token,
            )?;
            web.add_DOMContentLoaded(
                &DOMContentLoadedEventHandler::create(Box::new({
                    let weak = weak();
                    move |_, _| {
                        if let Some(core) = alive(&weak) {
                            core.advance(0.8);
                        }
                        Ok(())
                    }
                })),
                &mut token,
            )?;
            web.add_NavigationCompleted(
                &NavigationCompletedEventHandler::create(Box::new({
                    let weak = weak();
                    move |_, args| {
                        if let (Some(core), Some(args)) = (alive(&weak), args) {
                            core.completed(&args)?;
                        }
                        Ok(())
                    }
                })),
                &mut token,
            )?;
            web.add_SourceChanged(
                &SourceChangedEventHandler::create(Box::new({
                    let weak = weak();
                    move |web, args| {
                        // Moving inside a document asks nothing, so nothing else consumes this.
                        if let (Some(core), Some(web), Some(args)) = (alive(&weak), web, args)
                            && !flag(|out| args.IsNewDocument(out))
                        {
                            let url = text(|out| web.Source(out));
                            take_expected(&mut core.expected.borrow_mut(), &url);
                        }
                        changed(&weak)
                    }
                })),
                &mut token,
            )?;
            web.add_HistoryChanged(
                &HistoryChangedEventHandler::create(Box::new({
                    let weak = weak();
                    move |_, _| changed(&weak)
                })),
                &mut token,
            )?;
            web.add_DocumentTitleChanged(
                &DocumentTitleChangedEventHandler::create(Box::new({
                    let weak = weak();
                    move |_, _| changed(&weak)
                })),
                &mut token,
            )?;
            // A link for a new window opens in this page, through the same policy.
            web.add_NewWindowRequested(
                &NewWindowRequestedEventHandler::create(Box::new(|web, args| {
                    let (Some(web), Some(args)) = (web, args) else {
                        return Ok(());
                    };
                    args.SetHandled(true)?;
                    let url = text(|out| args.Uri(out));
                    if flag(|out| args.IsUserInitiated(out)) && loadable(&url) {
                        web.Navigate(&HSTRING::from(url))?;
                    }
                    Ok(())
                })),
                &mut token,
            )?;
            web.add_DownloadStarting(
                &DownloadStartingEventHandler::create(Box::new(|_, args| {
                    let Some(args) = args else { return Ok(()) };
                    args.SetCancel(true)?;
                    args.SetHandled(true)
                })),
                &mut token,
            )?;
            web.add_PermissionRequested(
                &PermissionRequestedEventHandler::create(Box::new(|_, args| match args {
                    Some(args) => args.SetState(COREWEBVIEW2_PERMISSION_STATE_DENY),
                    None => Ok(()),
                })),
                &mut token,
            )?;
            web.add_ScriptDialogOpening(
                &ScriptDialogOpeningEventHandler::create(Box::new({
                    let weak = weak();
                    move |_, args| match (alive(&weak), args) {
                        (Some(core), Some(args)) => core.dialog(args),
                        _ => Ok(()),
                    }
                })),
                &mut token,
            )?;
            web.add_WebResourceRequested(
                &WebResourceRequestedEventHandler::create(Box::new({
                    let (weak, environment) = (weak(), live.environment.clone());
                    move |_, args| match (alive(&weak), args) {
                        (Some(core), Some(args)) => core.serve(&environment, &args),
                        _ => Ok(()),
                    }
                })),
                &mut token,
            )?;
            web.add_ProcessFailed(
                &ProcessFailedEventHandler::create(Box::new({
                    let weak = weak();
                    move |_, args| {
                        let (Some(core), Some(args)) = (alive(&weak), args) else {
                            return Ok(());
                        };
                        let mut kind = Default::default();
                        args.ProcessFailedKind(&mut kind)?;
                        core.ended(kind);
                        Ok(())
                    }
                })),
                &mut token,
            )?;
            if messages {
                web.add_WebMessageReceived(
                    &WebMessageReceivedEventHandler::create(Box::new({
                        let weak = weak();
                        move |_, args| {
                            if let (Some(core), Some(args)) = (alive(&weak), args)
                                && let Some(value) = parse(&text(|out| args.WebMessageAsJson(out)))
                            {
                                core.send("message", value);
                            }
                            Ok(())
                        }
                    })),
                    &mut token,
                )?;
            }
            controller.add_GotFocus(
                &FocusChangedEventHandler::create(Box::new({
                    let weak = weak();
                    move |_, _| {
                        if let Some(core) = alive(&weak) {
                            eprintln!("TRACE got focus");
                            core.focused.set(true);
                            core.take_focus();
                        }
                        Ok(())
                    }
                })),
                &mut token,
            )?;
            controller.add_LostFocus(
                &FocusChangedEventHandler::create(Box::new({
                    let weak = weak();
                    move |_, _| {
                        if let Some(core) = alive(&weak) {
                            eprintln!("TRACE lost focus");
                            core.focused.set(false);
                        }
                        Ok(())
                    }
                })),
                &mut token,
            )?;
            controller.add_MoveFocusRequested(
                &MoveFocusRequestedEventHandler::create(Box::new({
                    let weak = weak();
                    move |_, args| {
                        let (Some(core), Some(args)) = (alive(&weak), args) else {
                            return Ok(());
                        };
                        let mut direction = Default::default();
                        args.Reason(&mut direction)?;
                        args.SetHandled(true)?;
                        core.leave(direction == COREWEBVIEW2_MOVE_FOCUS_REASON_PREVIOUS);
                        Ok(())
                    }
                })),
                &mut token,
            )
        }
    }

    fn put(self: &Rc<Self>, place: Option<Place>) {
        if self.place.replace(place) == place {
            return;
        }
        let weak = Rc::downgrade(self);
        self.run(move |live| {
            let (Ok(live), Some(core)) = (live, weak.upgrade()) else {
                return;
            };
            if !core.place.get().is_some_and(|place| place.seen()) {
                core.give_up_keyboard(live);
            }
            if let Err(error) = Place::apply(core.place.get(), live) {
                eprintln!("GPUI web view placement failed: {}", reason(&error));
            }
        });
    }

    fn request(&self, live: &Live, content: Content) -> Outcome {
        // SAFETY: These calls copy their arguments.
        unsafe {
            match content {
                Content::Url(url) => {
                    self.served.take();
                    self.expected.borrow_mut().push(plain(&url));
                    live.web.Navigate(&HSTRING::from(url))
                }
                Content::Html {
                    html,
                    base_url: None,
                } => {
                    self.served.take();
                    self.own_html.set(true);
                    live.web.NavigateToString(&HSTRING::from(html))
                }
                Content::Html {
                    html,
                    base_url: Some(base),
                } => {
                    let address = plain(&base);
                    self.expected.borrow_mut().push(address.clone());
                    self.served
                        .replace(Some((without_fragment(&address).into(), html)));
                    live.web.AddWebResourceRequestedFilter(
                        w!("*"),
                        COREWEBVIEW2_WEB_RESOURCE_CONTEXT_DOCUMENT,
                    )?;
                    live.web.Navigate(&HSTRING::from(address))
                }
            }
        }
    }

    fn serve(
        &self,
        environment: &ICoreWebView2Environment,
        args: &ICoreWebView2WebResourceRequestedEventArgs,
    ) -> Outcome {
        // SAFETY: The stream copies the HTML, and the response holds the stream.
        unsafe {
            let request = args.Request()?;
            let url = plain(&text(|out| request.Uri(out)));
            let html = self
                .served
                .borrow_mut()
                .take_if(|(address, _)| *address == without_fragment(&url));
            let Some((_, html)) = html else {
                return Ok(());
            };
            let body = SHCreateMemStream(Some(html.as_bytes()));
            let response = environment.CreateWebResourceResponse(
                body.as_ref(),
                200,
                w!("OK"),
                w!("Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store"),
            )?;
            args.SetResponse(&response)
        }
    }

    /// Whether the main frame may follow this address.
    fn starting(self: &Rc<Self>, args: &ICoreWebView2NavigationStartingEventArgs) -> bool {
        // SAFETY: Both calls only write to their argument.
        let (url, mut id) = unsafe { (text(|out| args.Uri(out)), 0) };
        let _ = unsafe { args.NavigationId(&mut id) };
        if !known(&url) {
            return false;
        }
        let own_html = scheme(&url).as_deref() == Some("data") && self.own_html.take();
        let expected = own_html || take_expected(&mut self.expected.borrow_mut(), &url);
        // WebView2 tries an address that failed again and again, which would drop the reason
        // and ask about it each time. Nothing else can ask for it, because a failed page is
        // empty, except the application.
        if !expected && self.failed.get() && *self.address.borrow() == url {
            return false;
        }
        if !expected && self.policy {
            // WebView2 waits for no later answer. Updating the window fails rather than
            // panics while GPUI is borrowed, and then the page stays where it is.
            let (key, group) = (self.key, self.group.clone());
            let allowed = self.window.update(&mut self.app.clone(), |_, _, cx| {
                ask_navigate(key, url.clone(), &group, cx)
            });
            if !matches!(allowed, Ok(true)) || self.closed.get() {
                return false;
            }
        }
        self.navigation.set(id);
        self.address.replace(url);
        self.failed.set(false);
        self.loading.set(true);
        self.progress.set(0.1);
        self.error.take();
        self.report();
        true
    }

    fn advance(self: &Rc<Self>, progress: f64) {
        if self.loading.get() {
            self.progress.set(progress);
            self.report();
        }
    }

    fn completed(self: &Rc<Self>, args: &ICoreWebView2NavigationCompletedEventArgs) -> Outcome {
        let (mut id, mut problem, mut answer) = (0, Default::default(), 0);
        // SAFETY: These calls only write to their argument.
        let success = unsafe {
            args.NavigationId(&mut id)?;
            args.WebErrorStatus(&mut problem)?;
            args.cast::<ICoreWebView2NavigationCompletedEventArgs2>()?
                .HttpStatusCode(&mut answer)?;
            flag(|out| args.IsSuccess(out))
        };
        if id != self.navigation.get() {
            return Ok(());
        }
        self.loading.set(false);
        self.progress.set(1.);
        // A server's own error page is a page too.
        if success || answer >= 400 {
            self.send("status", self.status());
            self.send("load", Value::Null);
        } else {
            // Leaving for another page and a refused or downloaded address are not failures.
            let harmless = [
                COREWEBVIEW2_WEB_ERROR_STATUS_OPERATION_CANCELED,
                COREWEBVIEW2_WEB_ERROR_STATUS_CONNECTION_ABORTED,
            ];
            if !harmless.contains(&problem) {
                self.error.replace(Some(describe(problem)));
                self.failed.set(true);
            }
            self.report();
        }
        Ok(())
    }

    fn ended(self: &Rc<Self>, kind: COREWEBVIEW2_PROCESS_FAILED_KIND) {
        match kind {
            COREWEBVIEW2_PROCESS_FAILED_KIND_BROWSER_PROCESS_EXITED => {
                let weak = Rc::downgrade(self);
                self.app
                    .spawn(async move |_| {
                        if let Some(core) = alive(&weak) {
                            core.fail("the browser process ended".into());
                        }
                    })
                    .detach();
            }
            COREWEBVIEW2_PROCESS_FAILED_KIND_RENDER_PROCESS_EXITED => {
                self.loading.set(false);
                self.error.replace(Some("the page process ended".into()));
                self.report();
            }
            // The browser starts its other processes again by itself.
            _ => {}
        }
    }

    fn dialog(&self, args: ICoreWebView2ScriptDialogOpeningEventArgs) -> Outcome {
        let mut kind = Default::default();
        // SAFETY: These calls only write to their argument. The deferral keeps args usable.
        let (deferral, url, message) = unsafe {
            args.Kind(&mut kind)?;
            (
                args.GetDeferral()?,
                text(|out| args.Uri(out)),
                text(|out| args.Message(out)),
            )
        };
        let answer = Answer::new(move |accepted| {
            // SAFETY: The deferral is completed once. Both fail only when the page is gone.
            unsafe {
                if accepted == Some(true) {
                    let _ = args.Accept();
                }
                let _ = deferral.Complete();
            }
        });
        let answers: &[&str] = match kind {
            COREWEBVIEW2_SCRIPT_DIALOG_KIND_ALERT => &["OK"],
            COREWEBVIEW2_SCRIPT_DIALOG_KIND_CONFIRM => &["OK", "Cancel"],
            COREWEBVIEW2_SCRIPT_DIALOG_KIND_BEFOREUNLOAD => {
                answer.give(true);
                return Ok(());
            }
            _ => return Ok(()),
        };
        let host = url::Url::parse(&url)
            .ok()
            .and_then(|url| url.host_str().map(str::to_string))
            .unwrap_or_default();
        let (title, window) = (prompt_title(&host), self.window);
        self.app
            .spawn(async move |cx| {
                let choice = window.update(cx, |_, window, cx| {
                    window.prompt(PromptLevel::Info, &title, Some(&message), answers, cx)
                });
                if let Ok(choice) = choice
                    && let Ok(index) = choice.await
                {
                    answer.give(index == 0);
                }
            })
            .detach();
        Ok(())
    }

    /// The page took the keyboard itself, for example through a click.
    fn take_focus(self: &Rc<Self>) {
        let core = self.clone();
        self.app
            .spawn(async move |cx| {
                // A closed window has no focus to keep.
                let _ = core.window.update(cx, |_, window, cx| {
                    window.focus(&core.focus, cx);
                });
            })
            .detach();
    }

    /// Tab went past the last control of the page.
    fn leave(self: &Rc<Self>, back: bool) {
        let core = self.clone();
        self.app
            .spawn(async move |cx| {
                core.return_keyboard();
                // A closed window has no controls to go to.
                let _ = core.window.update(cx, |_, window, cx| {
                    if back {
                        window.dispatch_action(Box::new(PreviousControl), cx);
                    } else {
                        window.dispatch_action(Box::new(NextControl), cx);
                    }
                });
            })
            .detach();
    }

    /// A page that goes away would take the keyboard of the window with it. The events of the
    /// browser can arrive in another order than the focus moved, so ask the system.
    fn give_up_keyboard(&self, live: &Live) {
        // SAFETY: Both calls only read, and accept windows that are gone.
        let (focus, inside) = unsafe {
            let focus = GetFocus();
            (focus, IsChild(live.frame, focus).as_bool())
        };
        eprintln!(
            "TRACE give up flag={} inside={inside} focus={focus:?} frame={:?} parent={:?}",
            self.focused.get(),
            live.frame,
            self.parent
        );
        if self.focused.take() || inside {
            self.return_keyboard();
            eprintln!("TRACE after {:?}", unsafe { GetFocus() });
        }
    }

    fn return_keyboard(&self) {
        // SAFETY: The parent belongs to this thread. Without it there is no keyboard to return.
        let _ = unsafe { SetFocus(Some(self.parent)) };
    }

    /// Several properties change together, so report them once, a moment later.
    fn report(self: &Rc<Self>) {
        if self.reporting.replace(true) {
            return;
        }
        let core = self.clone();
        self.app
            .spawn(async move |_| {
                core.reporting.set(false);
                core.send("status", core.status());
            })
            .detach();
    }

    fn status(&self) -> Value {
        let (mut url, mut title, mut back, mut forward) = Default::default();
        if let State::Open(Live { web, .. }) = &*self.state.borrow() {
            // SAFETY: These calls only write to their argument.
            unsafe {
                url = text(|out| web.Source(out));
                title = text(|out| web.DocumentTitle(out));
                back = flag(|out| web.CanGoBack(out));
                forward = flag(|out| web.CanGoForward(out));
            }
        }
        // WebView2 names a page without a title after its address.
        let address = url.split_once("://").map_or(url.as_str(), |(_, rest)| rest);
        if title == url || title.trim_end_matches('/') == address.trim_end_matches('/') {
            title.clear();
        }
        json!({
            "url": (!url.is_empty()).then_some(url),
            "title": title,
            "loading": self.loading.get(),
            "progress": self.progress.get(),
            "back": back,
            "forward": forward,
            "error": *self.error.borrow(),
        })
    }

    fn send(self: &Rc<Self>, kind: &'static str, value: Value) {
        let core = self.clone();
        self.app
            .spawn(async move |cx| {
                cx.update(|cx| {
                    if !core.closed.get() {
                        deliver(core.key, kind, &value, &core.group, cx);
                    }
                });
            })
            .detach();
    }
}

impl Live {
    fn close(&self, private: bool) {
        // SAFETY: Nothing uses the page after this. Each call fails only when the browser or
        // the window went first, and then there is nothing left to close.
        unsafe {
            if private {
                let _ = self.profile.Delete();
            }
            let _ = self.controller.Close();
            let _ = DestroyWindow(self.frame);
        }
    }

    fn answer(&self, ask: Ask, answer: Answer<Value>) {
        // A call that fails drops the handler, and the answer in it says the page closed.
        // SAFETY: The calls copy their arguments and keep their own reference to the handler.
        let _ =
            unsafe {
                match ask {
                    Ask::Cookies => self.cookies(move |found| {
                        answer.give(match found {
                            Ok(found) => json!([found, null]),
                            Err(error) => json!([null, error]),
                        });
                    }),
                    Ask::SetCookie(cookie) => match self.build(&cookie) {
                        Ok((jar, built)) => jar.AddOrUpdateCookie(&built).and_then(|()| {
                            // WebView2 does not say whether it kept the cookie.
                            self.cookies(move |found| {
                                let kept = found.is_ok_and(|found| {
                                    found.iter().any(|other| cookie.same(other))
                                });
                                answer.give(if kept { Value::Null } else { json!(REFUSED) });
                            })
                        }),
                        Err(_) => {
                            answer.give(json!(REFUSED));
                            Ok(())
                        }
                    },
                    Ask::DeleteCookie(cookie) => match self.build(&cookie) {
                        Ok((jar, built)) => jar.DeleteCookie(&built).and_then(|()| {
                            // Reading the cookies waits for the deletion.
                            self.cookies(move |found| {
                                answer
                                    .give(found.map_or_else(|error| json!(error), |_| Value::Null));
                            })
                        }),
                        Err(_) => {
                            answer.give(json!(REFUSED));
                            Ok(())
                        }
                    },
                    Ask::ClearData => self.profile.ClearBrowsingDataAll(
                        &ClearBrowsingDataCompletedHandler::create(Box::new(move |result| {
                            answer.give(
                                result.map_or_else(|error| json!(reason(&error)), |()| Value::Null),
                            );
                            Ok(())
                        })),
                    ),
                    Ask::Script(script) => self.web.ExecuteScriptWithResult(
                        &HSTRING::from(script),
                        &ExecuteScriptWithResultCompletedHandler::create(Box::new(
                            move |result, value| {
                                answer.give(match (result, value) {
                                    (Ok(()), Some(value)) => outcome(&value),
                                    (Err(error), _) => json!([null, reason(&error)]),
                                    (Ok(()), None) => json!([null, "the page closed"]),
                                });
                                Ok(())
                            },
                        )),
                    ),
                }
            };
    }

    fn cookies(&self, done: impl FnOnce(Result<Vec<Cookie>, String>) + 'static) -> Outcome {
        // SAFETY: An empty address asks for every cookie of the profile.
        unsafe {
            self.web.CookieManager()?.GetCookies(
                PCWSTR::null(),
                &GetCookiesCompletedHandler::create(Box::new(move |result, list| {
                    let found = result.and_then(|()| {
                        let Some(list) = list else {
                            return Ok(Vec::new());
                        };
                        let mut count = 0;
                        list.Count(&mut count)?;
                        (0..count)
                            .map(|index| read(&list.GetValueAtIndex(index)?))
                            .collect()
                    });
                    done(found.map_err(|error| reason(&error)));
                    Ok(())
                })),
            )
        }
    }

    fn build(
        &self,
        cookie: &Cookie,
    ) -> windows::core::Result<(ICoreWebView2CookieManager, ICoreWebView2Cookie)> {
        // SAFETY: The manager copies the strings into the new cookie.
        unsafe {
            let jar = self.web.CookieManager()?;
            let [name, value, domain, path] =
                [&cookie.name, &cookie.value, &cookie.domain, &cookie.path].map(HSTRING::from);
            let built = jar.CreateCookie(&name, &value, &domain, &path)?;
            if let Some(expires) = cookie.expires {
                built.SetExpires(expires)?;
            }
            built.SetIsSecure(cookie.secure)?;
            built.SetIsHttpOnly(cookie.http_only)?;
            // Chromium has no way to leave it out, and drops one with none that is not secure.
            built.SetSameSite(match cookie.same_site {
                None | Some(SameSite::Lax) => COREWEBVIEW2_COOKIE_SAME_SITE_KIND_LAX,
                Some(SameSite::Strict) => COREWEBVIEW2_COOKIE_SAME_SITE_KIND_STRICT,
            })?;
            Ok((jar, built))
        }
    }
}

impl Cookie {
    fn same(&self, other: &Self) -> bool {
        let named = |cookie: &Self| cookie.domain.trim_start_matches('.').to_ascii_lowercase();
        self.name == other.name
            && self.path == other.path
            && self.value == other.value
            && named(self) == named(other)
            && (self.secure, self.http_only) == (other.secure, other.http_only)
    }
}

fn read(cookie: &ICoreWebView2Cookie) -> windows::core::Result<Cookie> {
    let (mut expires, mut same_site) = (0., Default::default());
    // SAFETY: These calls only write to their argument.
    unsafe {
        cookie.Expires(&mut expires)?;
        cookie.SameSite(&mut same_site)?;
        Ok(Cookie {
            name: text(|out| cookie.Name(out)),
            value: text(|out| cookie.Value(out)),
            domain: text(|out| cookie.Domain(out)),
            path: text(|out| cookie.Path(out)),
            expires: (!flag(|out| cookie.IsSession(out))).then_some(expires),
            secure: flag(|out| cookie.IsSecure(out)),
            http_only: flag(|out| cookie.IsHttpOnly(out)),
            same_site: match same_site {
                COREWEBVIEW2_COOKIE_SAME_SITE_KIND_LAX => Some(SameSite::Lax),
                COREWEBVIEW2_COOKIE_SAME_SITE_KIND_STRICT => Some(SameSite::Strict),
                _ => None,
            },
        })
    }
}

fn outcome(result: &ICoreWebView2ExecuteScriptResult) -> Value {
    // SAFETY: These calls only write to their argument.
    unsafe {
        if flag(|out| result.Succeeded(out)) {
            return match parse(&text(|out| result.ResultAsJson(out))) {
                Some(value) => json!([value, null]),
                None => json!([null, "the result is not a JSON value"]),
            };
        }
        let message = result
            .Exception()
            .map(|error| text(|out| error.Message(out)))
            .unwrap_or_default();
        if message.is_empty() {
            json!([null, "the script failed"])
        } else {
            json!([null, message])
        }
    }
}

/// Nothing for values Ruby cannot read, and for oversized ones.
fn parse(json: &str) -> Option<Value> {
    if json.len() > MAX_MESSAGE {
        return None;
    }
    serde_json::from_str(json).ok().filter(readable)
}

fn alive(core: &Weak<Core>) -> Option<Rc<Core>> {
    core.upgrade().filter(|core| !core.closed.get())
}

fn changed(core: &Weak<Core>) -> Outcome {
    if let Some(core) = alive(core) {
        core.report();
    }
    Ok(())
}

fn known(url: &str) -> bool {
    matches!(
        scheme(url).as_deref(),
        Some("http" | "https" | "about" | "blob" | "data")
    )
}

fn without_fragment(url: &str) -> &str {
    url.split_once('#').map_or(url, |(address, _)| address)
}

/// Empty when the page is gone.
fn text(read: impl FnOnce(*mut PWSTR) -> Outcome) -> String {
    let mut value = PWSTR::null();
    if read(&mut value).is_err() {
        return String::new();
    }
    CoTaskMemPWSTR::from(value).to_string()
}

fn flag(read: impl FnOnce(*mut BOOL) -> Outcome) -> bool {
    let mut value = BOOL::default();
    read(&mut value).is_ok() && value.as_bool()
}

fn describe(problem: COREWEBVIEW2_WEB_ERROR_STATUS) -> String {
    match problem {
        COREWEBVIEW2_WEB_ERROR_STATUS_HOST_NAME_NOT_RESOLVED => "the server was not found",
        COREWEBVIEW2_WEB_ERROR_STATUS_CANNOT_CONNECT
        | COREWEBVIEW2_WEB_ERROR_STATUS_SERVER_UNREACHABLE => "could not connect to the server",
        COREWEBVIEW2_WEB_ERROR_STATUS_DISCONNECTED => "this computer is offline",
        COREWEBVIEW2_WEB_ERROR_STATUS_TIMEOUT => "the server did not answer in time",
        COREWEBVIEW2_WEB_ERROR_STATUS_CONNECTION_RESET => "the connection was lost",
        COREWEBVIEW2_WEB_ERROR_STATUS_REDIRECT_FAILED => "the redirect failed",
        COREWEBVIEW2_WEB_ERROR_STATUS_CERTIFICATE_COMMON_NAME_IS_INCORRECT
        | COREWEBVIEW2_WEB_ERROR_STATUS_CERTIFICATE_EXPIRED
        | COREWEBVIEW2_WEB_ERROR_STATUS_CLIENT_CERTIFICATE_CONTAINS_ERRORS
        | COREWEBVIEW2_WEB_ERROR_STATUS_CERTIFICATE_REVOKED
        | COREWEBVIEW2_WEB_ERROR_STATUS_CERTIFICATE_IS_INVALID => {
            "the certificate of the server is not valid"
        }
        other => return format!("the page could not be loaded ({})", other.0),
    }
    .into()
}
