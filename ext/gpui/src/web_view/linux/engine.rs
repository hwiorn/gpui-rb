//! Runs WebKitGTK on a thread of its own. GPUI has its own connection to the display and its
//! own event loop, so pages are drawn into windows that are never shown, and only pixels,
//! events and answers cross between the threads.
use super::api::{self, Api, GError, GList, Ptr, Rectangle, Text};
use crate::web_view::{
    Action, Ask, Config, Content, Cookie, SameSite, Source, depth::readable, loadable, plain,
    scheme, take_expected,
};
use serde_json::{Value, json};
use std::{
    cell::{Cell, RefCell},
    collections::HashMap,
    ffi::{CStr, CString, c_char, c_int, c_uint, c_void},
    os::unix::{ffi::OsStrExt, fs::DirBuilderExt},
    path::PathBuf,
    rc::Rc,
    sync::{OnceLock, mpsc},
    time::{Duration, Instant},
};

const MAX_MESSAGE: usize = 1_048_576;
/// The world of the script that receives messages, out of reach of the page's own scripts.
const WORLD: &CStr = c"gpui-messages";
const EVERYTHING: c_uint = (1 << 14) - 1;

pub type Key = (u64, u64);

/// An object that only the GTK thread uses. Other threads hand it back.
pub struct Handle(Ptr);

// SAFETY: The pointer is read on the GTK thread alone, see the functions taking a Handle.
unsafe impl Send for Handle {}

pub struct Pixels {
    pub width: u32,
    pub height: u32,
    pub bgra: Vec<u8>,
}

pub struct Choice {
    pub label: String,
    pub enabled: bool,
    pub heading: bool,
    pub selected: bool,
}

#[derive(Clone, Copy, PartialEq)]
pub enum Pointer {
    Arrow,
    Link,
    Text,
}

pub enum Event {
    Frame(Pixels),
    Status(Value),
    Load,
    Message(Value),
    Navigate {
        url: String,
        decision: Handle,
    },
    Dialog {
        host: String,
        message: String,
        confirm: bool,
        dialog: Handle,
    },
    Files {
        multiple: bool,
        request: Handle,
    },
    Menu {
        area: [f64; 4],
        choices: Vec<Choice>,
        menu: Handle,
    },
    MenuClosed,
    Pointer(Pointer),
    Caret([f64; 4]),
    Copied(String),
}

pub type Sender = async_channel::Sender<(Key, u64, Event)>;

struct Engine {
    api: Api,
    wayland: bool,
    started: Instant,
}

static ENGINE: OnceLock<Result<Engine, String>> = OnceLock::new();

thread_local! {
    static PAGES: RefCell<HashMap<Key, Rc<Page>>> = RefCell::default();
    /// Pages of one profile share its storage, which allows a single owner.
    static PROFILES: RefCell<HashMap<String, Ptr>> = RefCell::default();
    static INPUT_METHOD: Cell<usize> = const { Cell::new(0) };
}

struct Page {
    key: Key,
    serial: u64,
    sender: Sender,
    policy: bool,
    window: Ptr,
    view: Ptr,
    input: Ptr,
    size: Cell<[i32; 2]>,
    zoom: Cell<f64>,
    shown: Cell<u64>,
    expected: RefCell<Vec<String>>,
    /// Addresses allowed when their navigation began, until their response arrives.
    allowed: RefCell<Vec<String>>,
    /// The address of a link that asked for a new window.
    redirected: RefCell<Option<String>>,
    error: RefCell<Option<String>>,
    failed: Cell<bool>,
    reporting: Cell<bool>,
    drawing: Cell<bool>,
    stale: Cell<bool>,
    composing: RefCell<String>,
    closed: Cell<bool>,
}

/// Start GTK on first use. The error says what is missing.
pub fn start() -> Result<(), String> {
    ENGINE
        .get_or_init(boot)
        .as_ref()
        .map(|_| ())
        .map_err(Clone::clone)
}

fn boot() -> Result<Engine, String> {
    let (api, trap) = api::load()?;
    let (ready, started) = mpsc::channel::<Result<(Api, bool), String>>();
    std::thread::Builder::new()
        .name("gpui-web".into())
        .spawn(move || {
            // SAFETY: GTK is initialized and used on this thread only.
            unsafe {
                // The application's locale is not GTK's to change.
                (api.gtk_disable_setlocale)();
                if (api.gtk_init_check)(std::ptr::null_mut(), std::ptr::null_mut()) == 0 {
                    let _ = ready.send(Err("web views need an X11 or Wayland display".into()));
                    return;
                }
                start_scripts(&api);
                let display = (api.gdk_display_get_default)();
                let wayland = string((api.g_type_name_from_instance)(display)).contains("Wayland");
                if let Some(trap) = trap.filter(|_| !wayland) {
                    // Asking for the pointer over a window that is never shown is an X error,
                    // and GDK ends the whole process for one. Ignore errors on this connection.
                    trap(display);
                }
                let _ = ready.send(Ok((api, wayland)));
                if let Some(Ok(engine)) = wait_for_engine() {
                    (engine.api.gtk_main)();
                }
            }
        })
        .map_err(|error| error.to_string())?;
    let (api, wayland) = started
        .recv_timeout(Duration::from_secs(20))
        .map_err(|_| "GTK did not start".to_string())??;
    Ok(Engine {
        api,
        wayland,
        started: Instant::now(),
    })
}

/// WebKit suspends script threads with SIGUSR1, which Ruby programs can trap. Give it a
/// signal that nothing uses, but only in this process. WebKit reads its name from the
/// environment alone, and prints a harmless line about the option it does not know.
///
/// # Safety
/// On the GTK thread, before anything else in WebKit ran. Ruby's threads wait for the caller of
/// boot, which waits for this one. Threads of GPUI exist and could call getenv meanwhile; this
/// is the risk that any assignment to Ruby's ENV takes too, once for each process.
unsafe fn start_scripts(api: &Api) {
    const SIGNAL: &str = "JSC_SIGNAL_FOR_GC";
    let given = std::env::var_os(SIGNAL).is_some();
    // SAFETY: See above. The first object of WebKit starts its script engine.
    unsafe {
        if !given {
            std::env::set_var(SIGNAL, "40");
        }
        (api.g_object_unref)((api.webkit_website_data_manager_new_ephemeral)());
        if !given {
            std::env::remove_var(SIGNAL);
        }
    }
}

fn wait_for_engine() -> Option<&'static Result<Engine, String>> {
    // boot returns right after this thread sent its result.
    for _ in 0..1000 {
        if let Some(engine) = ENGINE.get() {
            return Some(engine);
        }
        std::thread::sleep(Duration::from_millis(1));
    }
    None
}

fn engine() -> &'static Engine {
    match ENGINE.get() {
        Some(Ok(engine)) => engine,
        _ => unreachable!("pages exist only after the engine started"),
    }
}

fn gtk() -> &'static Api {
    &engine().api
}

pub fn wayland() -> bool {
    engine().wayland
}

/// Run on the GTK thread, in the order of the calls.
fn run(job: impl FnOnce() + Send + 'static) {
    type Job = Box<dyn FnOnce() + Send>;
    unsafe extern "C" fn call(data: Ptr) -> c_int {
        // SAFETY: run passed this pointer, and GLib calls once because of the result.
        let job = unsafe { Box::from_raw(data.cast::<Job>()) };
        job();
        0
    }
    let Some(Ok(engine)) = ENGINE.get() else {
        return;
    };
    let job: Job = Box::new(job);
    // SAFETY: GLib allows adding a source from any thread.
    unsafe { (engine.api.g_idle_add_full)(0, call, Box::into_raw(Box::new(job)).cast(), None) };
}

fn with(key: Key, job: impl FnOnce(&Rc<Page>) + Send + 'static) {
    run(move || {
        let page = PAGES.with_borrow(|pages| pages.get(&key).cloned());
        if let Some(page) = page {
            job(&page);
        }
    });
}

fn string(text: Text) -> String {
    if text.is_null() {
        return String::new();
    }
    // SAFETY: The C functions return NUL-terminated strings that live through this call.
    unsafe { CStr::from_ptr(text) }
        .to_string_lossy()
        .into_owned()
}

/// Ruby and the JSON decoder refuse NUL; anything else that holds one is cut there.
fn c(text: &str) -> CString {
    let end = text.find('\0').unwrap_or(text.len());
    CString::new(&text[..end]).unwrap_or_default()
}

/// # Safety
/// error must be null or an owned GError.
unsafe fn take_error(error: *mut GError) -> Option<String> {
    if error.is_null() {
        return None;
    }
    // SAFETY: See above.
    unsafe {
        let message = string((*error).message);
        (gtk().g_error_free)(error);
        Some(message)
    }
}

// --- Pages

pub fn open(key: Key, serial: u64, config: &Config, sender: Sender) {
    let (policy, messages, profile) = (config.policy, config.messages, config.profile.clone());
    run(move || {
        // SAFETY: On the GTK thread, with the types of the C headers.
        let page = unsafe { build(key, serial, policy, messages, profile, sender) };
        PAGES.with_borrow_mut(|pages| pages.insert(key, page));
    });
}

pub fn close(key: Key) {
    run(move || {
        let page = PAGES.with_borrow_mut(|pages| pages.remove(&key));
        if let Some(page) = page {
            page.closed.set(true);
            // SAFETY: The window owns the view, and both were created for this page.
            unsafe { (gtk().gtk_widget_destroy)(page.window) };
        }
    });
}

unsafe fn context(profile: Option<String>) -> Ptr {
    let gtk = gtk();
    // SAFETY: Each constructor returns a new object, and the context keeps its manager.
    unsafe {
        let Some(profile) = profile else {
            let data = (gtk.webkit_website_data_manager_new_ephemeral)();
            let context = (gtk.webkit_web_context_new_with_website_data_manager)(data);
            (gtk.g_object_unref)(data);
            refuse_downloads(context);
            return context;
        };
        if let Some(context) = PROFILES.with_borrow(|known| known.get(&profile).copied()) {
            return (gtk.g_object_ref)(context);
        }
        let home = std::env::var_os("HOME")
            .map(PathBuf::from)
            .unwrap_or_default();
        let place = |variable: &str, otherwise: &str| {
            let base = std::env::var_os(variable)
                .map(PathBuf::from)
                .filter(|path| path.is_absolute())
                .unwrap_or_else(|| home.join(otherwise));
            let path = base.join("gpui-rb/web").join(&profile);
            // Cookies can be logins, so keep other users out. WebKit itself reports a
            // directory that it cannot use.
            let _ = std::fs::DirBuilder::new()
                .recursive(true)
                .mode(0o700)
                .create(&path);
            CString::new(path.as_os_str().as_bytes()).unwrap_or_default()
        };
        let data_dir = place("XDG_DATA_HOME", ".local/share");
        let cache_dir = place("XDG_CACHE_HOME", ".cache");
        let data = (gtk.webkit_website_data_manager_new)(
            c"base-data-directory".as_ptr(),
            data_dir.as_ptr(),
            c"base-cache-directory".as_ptr(),
            cache_dir.as_ptr(),
            std::ptr::null::<c_char>(),
        );
        let context = (gtk.webkit_web_context_new_with_website_data_manager)(data);
        (gtk.g_object_unref)(data);
        refuse_downloads(context);
        let jar =
            CString::new([data_dir.as_bytes(), b"/cookies.sqlite"].concat()).unwrap_or_default();
        const SQLITE: c_int = 1;
        (gtk.webkit_cookie_manager_set_persistent_storage)(
            (gtk.webkit_web_context_get_cookie_manager)(context),
            jar.as_ptr(),
            SQLITE,
        );
        PROFILES.with_borrow_mut(|known| known.insert(profile, context));
        (gtk.g_object_ref)(context)
    }
}

unsafe fn build(
    key: Key,
    serial: u64,
    policy: bool,
    messages: bool,
    profile: Option<String>,
    sender: Sender,
) -> Rc<Page> {
    let gtk = gtk();
    // SAFETY: Objects are created here and owned by the window; signal handlers own a
    // reference to the page and release it with their connection.
    unsafe {
        let window = (gtk.gtk_offscreen_window_new)();
        let context = context(profile);
        let none = std::ptr::null::<c_char>();
        let view = (gtk.g_object_new)(
            (gtk.webkit_web_view_get_type)(),
            c"web-context".as_ptr(),
            context,
            none,
        );
        (gtk.g_object_unref)(context);
        let input = (gtk.g_object_new)(input_method(), none);
        let page = Rc::new(Page {
            key,
            serial,
            sender,
            policy,
            window,
            view,
            input,
            size: Cell::new([1, 1]),
            zoom: Cell::new(1.),
            shown: Cell::new(0),
            expected: RefCell::default(),
            allowed: RefCell::default(),
            redirected: RefCell::default(),
            error: RefCell::default(),
            failed: Cell::default(),
            reporting: Cell::default(),
            drawing: Cell::default(),
            stale: Cell::default(),
            composing: RefCell::default(),
            closed: Cell::default(),
        });
        let settings = (gtk.webkit_web_view_get_settings)(view);
        const NEVER: c_int = 2;
        // Accelerated drawing needs a visible window, and on Wayland a second EGL display.
        (gtk.webkit_settings_set_hardware_acceleration_policy)(settings, NEVER);
        (gtk.webkit_settings_set_javascript_can_open_windows_automatically)(settings, 0);

        (gtk.g_object_set_data_full)(input, c"gpui-page".as_ptr(), share(&page), release);
        (gtk.webkit_web_view_set_input_method_context)(view, input);
        (gtk.g_object_unref)(input);

        if messages {
            listen(&page);
        }
        connect(&page, window, c"damage-event", damaged as *const c_void);
        connect(&page, view, c"decide-policy", decide as *const c_void);
        connect(&page, view, c"load-changed", load_changed as *const c_void);
        connect(&page, view, c"load-failed", load_failed as *const c_void);
        connect(
            &page,
            view,
            c"web-process-terminated",
            terminated as *const c_void,
        );
        connect(&page, view, c"script-dialog", dialog as *const c_void);
        connect(&page, view, c"run-file-chooser", choose as *const c_void);
        connect(
            &page,
            view,
            c"permission-request",
            permission as *const c_void,
        );
        connect(
            &page,
            view,
            c"show-option-menu",
            option_menu as *const c_void,
        );
        connect(&page, view, c"context-menu", context_menu as *const c_void);
        connect(
            &page,
            view,
            c"mouse-target-changed",
            hovered as *const c_void,
        );
        for name in [
            c"notify::uri",
            c"notify::title",
            c"notify::is-loading",
            c"notify::estimated-load-progress",
        ] {
            connect(&page, view, name, changed as *const c_void);
        }
        (gtk.gtk_container_add)(window, view);
        (gtk.gtk_widget_set_size_request)(view, 1, 1);
        (gtk.gtk_widget_show_all)(window);
        page
    }
}

fn share(page: &Rc<Page>) -> Ptr {
    Rc::into_raw(page.clone()).cast_mut().cast()
}

unsafe extern "C" fn release(data: Ptr) {
    // SAFETY: share created this reference.
    drop(unsafe { Rc::from_raw(data.cast::<Page>()) });
}

unsafe extern "C" fn disconnected(data: Ptr, _: Ptr) {
    // SAFETY: As for release.
    unsafe { release(data) };
}

unsafe fn connect(page: &Rc<Page>, object: Ptr, signal: &CStr, handler: *const c_void) {
    // SAFETY: Each handler below has the signature of its signal.
    unsafe {
        (gtk().g_signal_connect_data)(
            object,
            signal.as_ptr(),
            handler,
            share(page),
            disconnected,
            0,
        )
    };
}

/// # Safety
/// data must come from share and its connection must still exist.
unsafe fn shared<'a>(data: Ptr) -> &'a Page {
    // SAFETY: See above.
    unsafe { &*data.cast::<Page>() }
}

impl Page {
    fn send(&self, event: Event) {
        if !self.closed.get() {
            // Only the end of the application closes the channel.
            let _ = self.sender.try_send((self.key, self.serial, event));
        }
    }

    fn status(&self) -> Value {
        let gtk = gtk();
        // SAFETY: The view lives as long as the page is open.
        unsafe {
            let url = string((gtk.webkit_web_view_get_uri)(self.view));
            json!({
                "url": (!url.is_empty()).then_some(url),
                "title": string((gtk.webkit_web_view_get_title)(self.view)),
                "loading": (gtk.webkit_web_view_is_loading)(self.view) != 0,
                "progress": (gtk.webkit_web_view_get_estimated_load_progress)(self.view),
                "back": (gtk.webkit_web_view_can_go_back)(self.view) != 0,
                "forward": (gtk.webkit_web_view_can_go_forward)(self.view) != 0,
                "error": *self.error.borrow(),
            })
        }
    }

    /// Several properties change together, so report them once, a moment later.
    fn report(&self) {
        if !self.reporting.replace(true) {
            with(self.key, |page| {
                page.reporting.set(false);
                page.send(Event::Status(page.status()));
            });
        }
    }

    /// Send the pixels, unless the last ones are still on their way.
    fn draw(&self) {
        if self.closed.get() || self.drawing.get() {
            self.stale.set(true);
            return;
        }
        self.stale.set(false);
        // SAFETY: The offscreen surface belongs to GTK; the copy is created and freed here.
        if let Some(pixels) = unsafe { self.pixels() } {
            self.drawing.set(true);
            self.send(Event::Frame(pixels));
        }
    }

    unsafe fn pixels(&self) -> Option<Pixels> {
        let gtk = gtk();
        // SAFETY: cairo owns the buffer between create and destroy, and stride and height
        // describe it.
        unsafe {
            let from = (gtk.gtk_offscreen_window_get_surface)(self.window);
            if from.is_null() {
                return None;
            }
            let scale = (gtk.gtk_widget_get_scale_factor)(self.view).max(1);
            let [width, height] = self.size.get().map(|side| side * scale);
            const ARGB32: c_int = 0;
            let to = (gtk.cairo_image_surface_create)(ARGB32, width, height);
            (gtk.cairo_surface_set_device_scale)(to, scale.into(), scale.into());
            let canvas = (gtk.cairo_create)(to);
            (gtk.cairo_set_source_surface)(canvas, from, 0., 0.);
            (gtk.cairo_paint)(canvas);
            (gtk.cairo_destroy)(canvas);
            (gtk.cairo_surface_flush)(to);
            let data = (gtk.cairo_image_surface_get_data)(to);
            let pixels = (!data.is_null() && (gtk.cairo_surface_status)(to) == 0).then(|| {
                let row = width as usize * 4;
                let stride = (gtk.cairo_image_surface_get_stride)(to) as usize;
                let mut bgra = Vec::with_capacity(row * height as usize);
                for line in 0..height as usize {
                    bgra.extend_from_slice(std::slice::from_raw_parts(
                        data.add(line * stride),
                        row,
                    ));
                }
                Pixels {
                    width: width as u32,
                    height: height as u32,
                    bgra,
                }
            });
            (gtk.cairo_surface_destroy)(to);
            pixels
        }
    }
}

/// The last frame reached the window, so the next one may come.
pub fn drawn(key: Key) {
    with(key, |page| {
        page.drawing.set(false);
        if page.stale.get() {
            page.draw();
        }
    });
}

pub fn resize(key: Key, width: f64, height: f64, scale: f64) {
    with(key, move |page| {
        let gtk = gtk();
        // SAFETY: The view is a live widget.
        unsafe {
            // GTK rounds the scale of the display. Zoom covers the rest.
            let coarse = f64::from((gtk.gtk_widget_get_scale_factor)(page.view).max(1));
            let zoom = scale / coarse;
            let size = [width, height].map(|side| (side * zoom).round().clamp(1., 16_384.) as i32);
            page.zoom.set(zoom);
            page.size.set(size);
            (gtk.webkit_web_view_set_zoom_level)(page.view, zoom);
            (gtk.gtk_widget_set_size_request)(page.view, size[0], size[1]);
        }
        page.draw();
    });
}

pub fn load(key: Key, source: &Source) {
    let revision = source.revision;
    let (url, html, base) = match &source.content {
        Content::Url(url) => (Some(url.clone()), String::new(), None),
        Content::Html { html, base_url } => (None, html.clone(), base_url.clone()),
    };
    with(key, move |page| {
        if revision <= page.shown.get() {
            return;
        }
        page.shown.set(revision);
        let expected = url.as_deref().or(base.as_deref()).unwrap_or("about:blank");
        if page.policy {
            page.expected.borrow_mut().push(plain(expected));
        }
        // SAFETY: Both functions copy their strings.
        unsafe {
            match &url {
                Some(url) => (gtk().webkit_web_view_load_uri)(page.view, c(url).as_ptr()),
                None => {
                    let base = base.as_deref().map(c);
                    (gtk().webkit_web_view_load_html)(
                        page.view,
                        c(&html).as_ptr(),
                        base.as_ref().map_or(std::ptr::null(), |base| base.as_ptr()),
                    );
                }
            }
        }
    });
}

pub fn act(key: Key, action: Action) {
    with(key, move |page| {
        let gtk = gtk();
        // SAFETY: Each takes the live view.
        unsafe {
            match action {
                Action::Back => (gtk.webkit_web_view_go_back)(page.view),
                Action::Forward => (gtk.webkit_web_view_go_forward)(page.view),
                Action::Reload => (gtk.webkit_web_view_reload)(page.view),
                Action::Stop | Action::Close => (gtk.webkit_web_view_stop_loading)(page.view),
            }
        }
    });
}

// --- Signals

unsafe extern "C" fn damaged(_: Ptr, _: Ptr, data: Ptr) -> c_int {
    // SAFETY: GLib passes the data of the connection, here and in the handlers below.
    let page = unsafe { shared(data) };
    // One change can damage several areas, so copy once afterwards.
    if !page.stale.replace(true) && !page.drawing.get() {
        with(page.key, |page| page.draw());
    }
    0
}

unsafe extern "C" fn changed(_: Ptr, _: Ptr, data: Ptr) {
    unsafe { shared(data) }.report();
}

unsafe extern "C" fn load_changed(_: Ptr, event: c_int, data: Ptr) {
    const STARTED: c_int = 0;
    const FINISHED: c_int = 3;
    let page = unsafe { shared(data) };
    match event {
        STARTED => {
            page.failed.set(false);
            page.error.take();
            page.report();
        }
        FINISHED if !page.failed.get() => {
            // on_load reads the status, so send it first.
            page.send(Event::Status(page.status()));
            page.send(Event::Load);
        }
        _ => page.report(),
    }
}

unsafe extern "C" fn load_failed(
    _: Ptr,
    _: c_int,
    _: Text,
    error: *mut GError,
    data: Ptr,
) -> c_int {
    let page = unsafe { shared(data) };
    // SAFETY: WebKit owns the error during this call.
    let (domain, code, message) = unsafe {
        (
            string((gtk().g_quark_to_string)((*error).domain)),
            (*error).code,
            string((*error).message),
        )
    };
    page.failed.set(true);
    // Leaving for another page and a refused or downloaded address are not failures.
    let harmless =
        (domain.contains("Network") && code == 302) || (domain.contains("Policy") && code == 102);
    if !harmless {
        page.error.replace(Some(message));
    }
    page.report();
    // The application shows the error, not WebKit.
    1
}

unsafe extern "C" fn terminated(_: Ptr, _: c_int, data: Ptr) {
    let page = unsafe { shared(data) };
    page.error.replace(Some("the page process ended".into()));
    page.report();
}

fn take(addresses: &mut Vec<String>, url: &str) -> bool {
    let before = addresses.len();
    addresses.retain(|address| address != url);
    addresses.len() < before
}

unsafe extern "C" fn decide(_: Ptr, decision: Ptr, kind: c_int, data: Ptr) -> c_int {
    const NAVIGATION: c_int = 0;
    const NEW_WINDOW: c_int = 1;
    const OTHER: c_int = 5;
    let page = unsafe { shared(data) };
    let gtk = gtk();
    // SAFETY: The decision has the type that its kind names.
    unsafe {
        if kind != NAVIGATION && kind != NEW_WINDOW {
            let main =
                (gtk.webkit_response_policy_decision_is_main_frame_main_resource)(decision) != 0;
            let url = string((gtk.webkit_uri_request_get_uri)((gtk
                .webkit_response_policy_decision_get_request)(
                decision
            )));
            if (gtk.webkit_response_policy_decision_is_mime_type_supported)(decision) == 0 {
                // WebKitGTK would download it.
                (gtk.webkit_policy_decision_ignore)(decision);
                return 1;
            }
            let known = take(&mut page.allowed.borrow_mut(), &url);
            if !main || !page.policy || known {
                (gtk.webkit_policy_decision_use)(decision);
                return 1;
            }
            page.ask(url, decision);
            return 1;
        }
        let action = (gtk.webkit_navigation_policy_decision_get_navigation_action)(decision);
        let request = (gtk.webkit_navigation_action_get_request)(action);
        let url = string((gtk.webkit_uri_request_get_uri)(request));
        if kind == NEW_WINDOW {
            // A link for a new window opens in this page, through the same policy.
            (gtk.webkit_policy_decision_ignore)(decision);
            if loadable(&url) {
                page.redirected.replace(Some(url));
                (gtk.webkit_web_view_load_request)(page.view, request);
            }
            return 1;
        }
        if !matches!(
            scheme(&url).as_deref(),
            Some("http" | "https" | "about" | "blob" | "data")
        ) {
            (gtk.webkit_policy_decision_ignore)(decision);
            return 1;
        }
        // An answer counts for one navigation. What is left of an earlier one to this address,
        // which may have been that of an inner frame, ends here.
        take(&mut page.allowed.borrow_mut(), &url);
        let redirected = page
            .redirected
            .borrow_mut()
            .take_if(|link| *link == url)
            .is_some();
        if page.policy && take_expected(&mut page.expected.borrow_mut(), &url) {
            page.allowed.borrow_mut().push(url);
        } else if page.policy
            && (redirected || (gtk.webkit_navigation_action_get_navigation_type)(action) != OTHER)
        {
            page.ask(url, decision);
            return 1;
        }
        // WebKitGTK does not say here which frame moves. What a script or a redirect starts
        // is asked with its response, where it does, so that frames never ask.
        (gtk.webkit_policy_decision_use)(decision);
        1
    }
}

impl Page {
    unsafe fn ask(&self, url: String, decision: Ptr) {
        // SAFETY: The reference returns in answer_navigation.
        let decision = Handle(unsafe { (gtk().g_object_ref)(decision) });
        self.send(Event::Navigate { url, decision });
    }
}

pub fn answer_navigation(key: Key, url: String, decision: Handle, allowed: bool) {
    run(move || {
        // Move the whole handle; its pointer alone may not change threads.
        let Handle(decision) = { decision };
        let page = PAGES.with_borrow(|pages| pages.get(&key).cloned());
        let gtk = gtk();
        // SAFETY: ask kept this reference.
        unsafe {
            match page {
                Some(page) if allowed => {
                    page.allowed.borrow_mut().push(url);
                    (gtk.webkit_policy_decision_use)(decision);
                }
                _ => (gtk.webkit_policy_decision_ignore)(decision),
            }
            (gtk.g_object_unref)(decision);
        }
    });
}

unsafe extern "C" fn dialog(view: Ptr, dialog: Ptr, data: Ptr) -> c_int {
    const ALERT: c_int = 0;
    const CONFIRM: c_int = 1;
    const LEAVE: c_int = 3;
    let page = unsafe { shared(data) };
    let gtk = gtk();
    // SAFETY: The reference returns in answer_dialog.
    unsafe {
        match (gtk.webkit_script_dialog_get_dialog_type)(dialog) {
            kind @ (ALERT | CONFIRM) => {
                let address = string((gtk.webkit_web_view_get_uri)(view));
                page.send(Event::Dialog {
                    host: url::Url::parse(&address)
                        .ok()
                        .and_then(|url| url.host_str().map(Into::into))
                        .unwrap_or_default(),
                    message: string((gtk.webkit_script_dialog_get_message)(dialog)),
                    confirm: kind == CONFIRM,
                    dialog: Handle((gtk.webkit_script_dialog_ref)(dialog)),
                });
            }
            LEAVE => (gtk.webkit_script_dialog_confirm_set_confirmed)(dialog, 1),
            // prompt() gets no text.
            _ => {}
        }
    }
    1
}

pub fn answer_dialog(dialog: Handle, confirm: bool, accepted: bool) {
    run(move || {
        let Handle(dialog) = { dialog };
        let gtk = gtk();
        // SAFETY: The signal handler kept this reference.
        unsafe {
            if confirm {
                (gtk.webkit_script_dialog_confirm_set_confirmed)(dialog, accepted.into());
            }
            (gtk.webkit_script_dialog_close)(dialog);
            (gtk.webkit_script_dialog_unref)(dialog);
        }
    });
}

unsafe extern "C" fn choose(_: Ptr, request: Ptr, data: Ptr) -> c_int {
    let page = unsafe { shared(data) };
    // SAFETY: The reference returns in answer_files.
    unsafe {
        page.send(Event::Files {
            multiple: (gtk().webkit_file_chooser_request_get_select_multiple)(request) != 0,
            request: Handle((gtk().g_object_ref)(request)),
        });
    }
    1
}

pub fn answer_files(request: Handle, paths: Option<Vec<PathBuf>>) {
    run(move || {
        let Handle(request) = { request };
        let paths: Vec<CString> = paths
            .unwrap_or_default()
            .iter()
            .filter_map(|path| CString::new(path.as_os_str().as_bytes()).ok())
            .collect();
        let mut files: Vec<Text> = paths.iter().map(|path| path.as_ptr()).collect();
        files.push(std::ptr::null());
        // SAFETY: The array ends with null and is copied; choose kept the request.
        unsafe {
            if paths.is_empty() {
                (gtk().webkit_file_chooser_request_cancel)(request);
            } else {
                (gtk().webkit_file_chooser_request_select_files)(request, files.as_ptr());
            }
            (gtk().g_object_unref)(request);
        }
    });
}

unsafe extern "C" fn download(_: Ptr, download: Ptr, _: Ptr) {
    // WebKitGTK saves a file without asking anyone.
    // SAFETY: WebKit passes a live download.
    unsafe { (gtk().webkit_download_cancel)(download) };
}

unsafe extern "C" fn no_data(_: Ptr, _: Ptr) {}

/// # Safety
/// context must be a new WebKitWebContext.
unsafe fn refuse_downloads(context: Ptr) {
    // SAFETY: download has the signature of this signal and uses no data.
    unsafe {
        (gtk().g_signal_connect_data)(
            context,
            c"download-started".as_ptr(),
            download as *const c_void,
            std::ptr::null_mut(),
            no_data,
            0,
        )
    };
}

unsafe extern "C" fn permission(_: Ptr, request: Ptr, _: Ptr) -> c_int {
    // SAFETY: WebKit passes a live request.
    unsafe { (gtk().webkit_permission_request_deny)(request) };
    1
}

unsafe extern "C" fn context_menu(_: Ptr, _: Ptr, _: Ptr, _: Ptr, _: Ptr) -> c_int {
    // GTK would open its own menu window.
    1
}

unsafe extern "C" fn hovered(_: Ptr, target: Ptr, _: c_uint, data: Ptr) {
    let gtk = gtk();
    // SAFETY: WebKit passes a live hit test result.
    let pointer = unsafe {
        if (gtk.webkit_hit_test_result_context_is_link)(target) != 0 {
            Pointer::Link
        } else if (gtk.webkit_hit_test_result_context_is_editable)(target) != 0
            || (gtk.webkit_hit_test_result_context_is_selection)(target) != 0
        {
            Pointer::Text
        } else {
            Pointer::Arrow
        }
    };
    unsafe { shared(data) }.send(Event::Pointer(pointer));
}

unsafe extern "C" fn option_menu(
    _: Ptr,
    menu: Ptr,
    _: Ptr,
    area: *const Rectangle,
    data: Ptr,
) -> c_int {
    let gtk = gtk();
    // SAFETY: The reference returns in answer_menu. Items belong to the menu.
    unsafe {
        let page = std::mem::ManuallyDrop::new(Rc::from_raw(data.cast::<Page>()));
        let choices = (0..(gtk.webkit_option_menu_get_n_items)(menu))
            .map(|index| {
                let item = (gtk.webkit_option_menu_get_item)(menu, index);
                Choice {
                    label: string((gtk.webkit_option_menu_item_get_label)(item)),
                    enabled: (gtk.webkit_option_menu_item_is_enabled)(item) != 0,
                    heading: (gtk.webkit_option_menu_item_is_group_label)(item) != 0,
                    selected: (gtk.webkit_option_menu_item_is_selected)(item) != 0,
                }
            })
            .collect();
        connect(&page, menu, c"close", menu_closed as *const c_void);
        let area = &*area;
        page.send(Event::Menu {
            area: page.logical([area.x, area.y, area.width, area.height]),
            choices,
            menu: Handle((gtk.g_object_ref)(menu)),
        });
    }
    1
}

unsafe extern "C" fn menu_closed(_: Ptr, data: Ptr) {
    unsafe { shared(data) }.send(Event::MenuClosed);
}

pub fn answer_menu(menu: Handle, choice: Option<u32>) {
    run(move || {
        let Handle(menu) = { menu };
        // SAFETY: option_menu kept this reference.
        unsafe {
            if let Some(index) = choice {
                (gtk().webkit_option_menu_activate_item)(menu, index);
            }
            (gtk().webkit_option_menu_close)(menu);
            (gtk().g_object_unref)(menu);
        }
    });
}

// --- Messages

/// WebKitGTK does not tell which frame sent a message. Only the main frame gets these scripts,
/// and the handler itself lives in a world that page scripts cannot reach.
unsafe fn listen(page: &Rc<Page>) {
    const TOP_FRAME: c_int = 1;
    const AT_START: c_int = 0;
    let gtk = gtk();
    let none = std::ptr::null();
    let inner = c"addEventListener('gpui-message', event => window.webkit.messageHandlers.gpui.postMessage(event.detail))";
    let outer = c"(() => {
  const gpui = { postMessage(value) {
    dispatchEvent(new CustomEvent('gpui-message', { detail: JSON.stringify(value === undefined ? null : value) }));
  } };
  window.webkit = { ...window.webkit, messageHandlers: { ...window.webkit?.messageHandlers, gpui } };
})()";
    // SAFETY: The manager copies the scripts and belongs to the view.
    unsafe {
        let manager = (gtk.webkit_web_view_get_user_content_manager)(page.view);
        connect(
            page,
            manager,
            c"script-message-received::gpui",
            message as *const c_void,
        );
        (gtk.webkit_user_content_manager_register_script_message_handler_in_world)(
            manager,
            c"gpui".as_ptr(),
            WORLD.as_ptr(),
        );
        for script in [
            (gtk.webkit_user_script_new_for_world)(
                inner.as_ptr(),
                TOP_FRAME,
                AT_START,
                WORLD.as_ptr(),
                none,
                none,
            ),
            (gtk.webkit_user_script_new)(outer.as_ptr(), TOP_FRAME, AT_START, none, none),
        ] {
            (gtk.webkit_user_content_manager_add_script)(manager, script);
            (gtk.webkit_user_script_unref)(script);
        }
    }
}

unsafe extern "C" fn message(_: Ptr, result: Ptr, data: Ptr) {
    // SAFETY: The result owns its value.
    let value = unsafe { to_json((gtk().webkit_javascript_result_get_js_value)(result)) };
    // The page sent JSON text inside a string.
    let value = value.and_then(|text| serde_json::from_str(text.as_str()?).ok());
    if let Some(value) = value.filter(readable) {
        unsafe { shared(data) }.send(Event::Message(value));
    }
}

/// Nothing for values JSON cannot hold, such as NaN and functions, and for oversized ones.
unsafe fn to_json(value: Ptr) -> Option<Value> {
    let gtk = gtk();
    // SAFETY: value is a live JSCValue, and the text is freed after the copy.
    unsafe {
        if value.is_null() || (gtk.jsc_value_is_undefined)(value) != 0 {
            return Some(Value::Null);
        }
        if (gtk.jsc_value_is_number)(value) != 0 && !(gtk.jsc_value_to_double)(value).is_finite() {
            return None;
        }
        let text = (gtk.jsc_value_to_json)(value, 0);
        if text.is_null() {
            return None;
        }
        let bytes = CStr::from_ptr(text).to_bytes();
        let value = (bytes.len() <= MAX_MESSAGE)
            .then(|| serde_json::from_slice(bytes).ok())
            .flatten();
        (gtk.g_free)(text.cast());
        value.filter(readable)
    }
}

// --- Requests with an answer

pub type Reply = async_channel::Sender<Value>;

struct Pending {
    reply: Reply,
    cookie: Ptr,
}

fn pending(reply: Reply, cookie: Ptr) -> Ptr {
    Box::into_raw(Box::new(Pending { reply, cookie })).cast()
}

impl Pending {
    /// # Safety
    /// data must come from pending, once.
    unsafe fn answer(data: Ptr, value: Value) {
        // SAFETY: See above. The cookie was created for this request.
        unsafe {
            let pending = Box::from_raw(data.cast::<Self>());
            if !pending.cookie.is_null() {
                (gtk().soup_cookie_free)(pending.cookie);
            }
            // A window that closed in the meantime no longer waits.
            let _ = pending.reply.try_send(value);
        }
    }
}

pub fn ask(key: Key, ask: Ask, reply: Reply) {
    with(key, move |page| {
        let gtk = gtk();
        let none = std::ptr::null_mut();
        // SAFETY: Each callback below belongs to its function and frees the data.
        unsafe {
            let context = (gtk.webkit_web_view_get_context)(page.view);
            let jar = (gtk.webkit_web_context_get_cookie_manager)(context);
            match ask {
                Ask::Cookies => (gtk.webkit_cookie_manager_get_all_cookies)(
                    jar,
                    none,
                    cookies_read,
                    pending(reply, none),
                ),
                Ask::SetCookie(cookie) => {
                    let cookie = bake(&cookie);
                    (gtk.webkit_cookie_manager_add_cookie)(
                        jar,
                        cookie,
                        none,
                        cookie_added,
                        pending(reply, cookie),
                    );
                }
                Ask::DeleteCookie(cookie) => {
                    let cookie = bake(&cookie);
                    (gtk.webkit_cookie_manager_delete_cookie)(
                        jar,
                        cookie,
                        none,
                        cookie_deleted,
                        pending(reply, cookie),
                    );
                }
                Ask::ClearData => {
                    let data = (gtk.webkit_web_context_get_website_data_manager)(context);
                    (gtk.webkit_website_data_manager_clear)(
                        data,
                        EVERYTHING,
                        0,
                        none,
                        data_cleared,
                        pending(reply, none),
                    );
                }
                Ask::Script(script) => (gtk.webkit_web_view_evaluate_javascript)(
                    page.view,
                    c(&script).as_ptr(),
                    -1,
                    std::ptr::null(),
                    std::ptr::null(),
                    none,
                    script_ran,
                    pending(reply, none),
                ),
            }
        }
    });
}

unsafe extern "C" fn cookies_read(jar: Ptr, result: Ptr, data: Ptr) {
    let gtk = gtk();
    // SAFETY: finish returns an owned list of cookies or an owned error.
    unsafe {
        let mut error = std::ptr::null_mut();
        let list = (gtk.webkit_cookie_manager_get_all_cookies_finish)(jar, result, &mut error);
        let value = match take_error(error) {
            Some(error) => json!([null, error]),
            None => {
                let mut found = Vec::new();
                let mut item = list;
                while !item.is_null() {
                    found.push(read((*item).data));
                    item = (*item).next;
                }
                json!([found, null])
            }
        };
        (gtk.g_list_free_full)(list, gtk.soup_cookie_free);
        Pending::answer(data, value);
    }
}

type Finish = unsafe extern "C" fn(Ptr, Ptr, *mut *mut GError) -> c_int;

unsafe fn finished(finish: Finish, source: Ptr, result: Ptr, data: Ptr) {
    // SAFETY: finish belongs to the operation that called back.
    unsafe {
        let mut error = std::ptr::null_mut();
        let done = finish(source, result, &mut error) != 0;
        let value = match take_error(error) {
            Some(error) => json!(error),
            None if !done => json!("the system refused this request"),
            None => Value::Null,
        };
        Pending::answer(data, value);
    }
}

unsafe extern "C" fn cookie_added(jar: Ptr, result: Ptr, data: Ptr) {
    unsafe {
        finished(
            gtk().webkit_cookie_manager_add_cookie_finish,
            jar,
            result,
            data,
        )
    };
}

unsafe extern "C" fn cookie_deleted(jar: Ptr, result: Ptr, data: Ptr) {
    unsafe {
        finished(
            gtk().webkit_cookie_manager_delete_cookie_finish,
            jar,
            result,
            data,
        )
    };
}

unsafe extern "C" fn data_cleared(manager: Ptr, result: Ptr, data: Ptr) {
    unsafe {
        finished(
            gtk().webkit_website_data_manager_clear_finish,
            manager,
            result,
            data,
        )
    };
}

unsafe extern "C" fn script_ran(view: Ptr, result: Ptr, data: Ptr) {
    let gtk = gtk();
    // SAFETY: finish returns an owned value or an owned error.
    unsafe {
        let mut error = std::ptr::null_mut();
        let value = (gtk.webkit_web_view_evaluate_javascript_finish)(view, result, &mut error);
        let answer = match take_error(error) {
            Some(error) => json!([null, error]),
            None => match to_json(value) {
                Some(value) => json!([value, null]),
                None => json!([null, "the result is not a JSON value"]),
            },
        };
        if !value.is_null() {
            (gtk.g_object_unref)(value);
        }
        Pending::answer(data, answer);
    }
}

const LAX: c_int = 1;
const STRICT: c_int = 2;

unsafe fn bake(cookie: &Cookie) -> Ptr {
    let gtk = gtk();
    const SESSION: c_int = -1;
    // SAFETY: soup copies the strings and the date.
    unsafe {
        let baked = (gtk.soup_cookie_new)(
            c(&cookie.name).as_ptr(),
            c(&cookie.value).as_ptr(),
            c(&cookie.domain).as_ptr(),
            c(&cookie.path).as_ptr(),
            SESSION,
        );
        (gtk.soup_cookie_set_secure)(baked, cookie.secure.into());
        (gtk.soup_cookie_set_http_only)(baked, cookie.http_only.into());
        (gtk.soup_cookie_set_same_site_policy)(
            baked,
            // libsoup cannot leave it out, and drops a cookie with none that is not secure.
            match cookie.same_site {
                None | Some(SameSite::Lax) => LAX,
                Some(SameSite::Strict) => STRICT,
            },
        );
        if let Some(expires) = cookie.expires {
            let date = (gtk.g_date_time_new_from_unix_utc)(expires as i64);
            if !date.is_null() {
                (gtk.soup_cookie_set_expires)(baked, date);
                (gtk.g_date_time_unref)(date);
            }
        }
        baked
    }
}

unsafe fn read(cookie: Ptr) -> Cookie {
    let gtk = gtk();
    // SAFETY: cookie is a live SoupCookie that owns what these return.
    unsafe {
        let expires = (gtk.soup_cookie_get_expires)(cookie);
        Cookie {
            name: string((gtk.soup_cookie_get_name)(cookie)),
            value: string((gtk.soup_cookie_get_value)(cookie)),
            domain: string((gtk.soup_cookie_get_domain)(cookie)),
            path: string((gtk.soup_cookie_get_path)(cookie)),
            expires: (!expires.is_null()).then(|| (gtk.g_date_time_to_unix)(expires) as f64),
            secure: (gtk.soup_cookie_get_secure)(cookie) != 0,
            http_only: (gtk.soup_cookie_get_http_only)(cookie) != 0,
            same_site: match (gtk.soup_cookie_get_same_site_policy)(cookie) {
                LAX => Some(SameSite::Lax),
                STRICT => Some(SameSite::Strict),
                _ => None,
            },
        }
    }
}

// --- Input

/// The layout of a GdkEvent on 64-bit Linux. Each kind of event uses a part of it.
struct Input(Ptr);

impl Input {
    /// # Safety
    /// On the GTK thread, with a realized view.
    unsafe fn new(page: &Page, kind: c_int, keyboard: bool) -> Self {
        let gtk = gtk();
        // SAFETY: gdk_event_free releases the window reference.
        unsafe {
            let event = Self((gtk.gdk_event_new)(kind));
            let window = (gtk.gtk_widget_get_window)(page.view);
            event.put(8, (gtk.g_object_ref)(window));
            let seat = (gtk.gdk_display_get_default_seat)((gtk.gdk_display_get_default)());
            if !seat.is_null() {
                let device = if keyboard {
                    (gtk.gdk_seat_get_keyboard)(seat)
                } else {
                    (gtk.gdk_seat_get_pointer)(seat)
                };
                if !device.is_null() {
                    (gtk.gdk_event_set_device)(event.0, device);
                }
            }
            event
        }
    }

    /// # Safety
    /// offset and T must match a field of this kind of event.
    unsafe fn put<T>(&self, offset: usize, value: T) {
        // SAFETY: gdk_event_new allocates a whole GdkEvent of 96 bytes.
        unsafe { self.0.cast::<u8>().add(offset).cast::<T>().write(value) };
    }

    unsafe fn time(&self) {
        let now = engine().started.elapsed().as_millis() as u32;
        // SAFETY: Key, button, motion and scroll events have their time here.
        unsafe { self.put(20, now.max(1)) };
    }

    unsafe fn give(self, page: &Page) {
        // SAFETY: The view handles the event before it is freed.
        unsafe { (gtk().gtk_widget_event)(page.view, self.0) };
    }
}

impl Drop for Input {
    fn drop(&mut self) {
        // SAFETY: new allocated it.
        unsafe { (gtk().gdk_event_free)(self.0) };
    }
}

pub fn press(key: Key, [x, y]: [f64; 2], button: u32, down: bool, state: u32) {
    with(key, move |page| {
        let held = if down { 0 } else { 1 << (7 + button) };
        // SAFETY: GdkEventButton.
        unsafe {
            let event = Input::new(page, if down { 4 } else { 7 }, false);
            event.time();
            let zoom = page.zoom.get();
            for offset in [24, 64] {
                event.put(offset, x * zoom);
                event.put(offset + 8, y * zoom);
            }
            event.put(48, state | held);
            event.put(52, button);
            event.give(page);
        }
    });
}

pub fn motion(key: Key, [x, y]: [f64; 2], state: u32) {
    with(key, move |page| {
        // SAFETY: GdkEventMotion.
        unsafe {
            let event = Input::new(page, 3, false);
            event.time();
            let zoom = page.zoom.get();
            for offset in [24, 64] {
                event.put(offset, x * zoom);
                event.put(offset + 8, y * zoom);
            }
            event.put(48, state);
            event.give(page);
        }
    });
}

/// The distance counts wheel steps, downwards and to the right.
pub fn scroll(key: Key, [x, y]: [f64; 2], [dx, dy]: [f64; 2], state: u32) {
    with(key, move |page| {
        const SMOOTH: u32 = 4;
        // SAFETY: GdkEventScroll.
        unsafe {
            let event = Input::new(page, 31, false);
            event.time();
            let zoom = page.zoom.get();
            for offset in [24, 56] {
                event.put(offset, x * zoom);
                event.put(offset + 8, y * zoom);
            }
            event.put(40, state);
            event.put(44, SMOOTH);
            event.put(72, dx);
            event.put(80, dy);
            event.give(page);
        }
    });
}

pub enum Typed {
    Named(u32),
    Character(char),
}

/// Where the user's keyboard has this key. GTK looks up shortcuts by place, not by symbol.
///
/// # Safety
/// On the GTK thread.
unsafe fn keyboard_place(value: c_uint) -> Option<(u16, u8)> {
    let gtk = gtk();
    // SAFETY: GTK allocates the entries, and the first is read before they are freed.
    unsafe {
        let keymap = (gtk.gdk_keymap_get_for_display)((gtk.gdk_display_get_default)());
        let (mut entries, mut count) = (std::ptr::null_mut(), 0);
        if keymap.is_null()
            || (gtk.gdk_keymap_get_entries_for_keyval)(keymap, value, &mut entries, &mut count) == 0
        {
            return None;
        }
        let place = (count > 0).then(|| ((*entries).keycode as u16, (*entries).group as u8));
        (gtk.g_free)(entries.cast());
        place
    }
}

pub fn press_key(key: Key, typed: Typed, code: u16, down: bool, state: u32) {
    with(key, move |page| {
        let gtk = gtk();
        // SAFETY: GdkEventKey; gdk_event_free releases the string.
        unsafe {
            let (value, text) = match typed {
                Typed::Named(value) => (value, String::new()),
                Typed::Character(letter) => (
                    (gtk.gdk_unicode_to_keyval)(letter.into()),
                    letter.to_string(),
                ),
            };
            let event = Input::new(page, if down { 8 } else { 9 }, true);
            event.time();
            event.put(24, state);
            event.put(28, value);
            event.put(32, text.len() as c_int);
            event.put(40, (gtk.g_strdup)(c(&text).as_ptr()));
            let (code, group) = keyboard_place(value).unwrap_or((code, 0));
            event.put(48, code);
            event.put(50, group);
            event.give(page);
        }
    });
}

pub fn focus(key: Key, focused: bool) {
    with(key, move |page| {
        let gtk = gtk();
        // SAFETY: GdkEventFocus, for a window that GTK itself never focuses.
        unsafe {
            if focused {
                (gtk.gtk_widget_grab_focus)(page.view);
            }
            let event = Input::new(page, 12, true);
            event.put(18, i16::from(focused));
            (gtk.gtk_widget_send_focus_change)(page.window, event.0);
            (gtk.gtk_widget_send_focus_change)(page.view, event.0);
        }
    });
}

// --- Clipboard on Wayland, which only serves the connection that has the input

fn clipboard() -> Ptr {
    // SAFETY: GTK keeps its clipboards.
    unsafe { (gtk().gtk_clipboard_get)((gtk().gdk_atom_intern)(c"CLIPBOARD".as_ptr(), 0)) }
}

pub fn copy(key: Key, cut: bool) {
    unsafe extern "C" fn copied(_: Ptr, text: Text, data: Ptr) {
        // SAFETY: data is the reference from share, released after this only use.
        unsafe {
            let text = string(text);
            if !text.is_empty() {
                shared(data).send(Event::Copied(text));
            }
            release(data);
        }
    }
    unsafe extern "C" fn after(view: Ptr, result: Ptr, data: Ptr) {
        // SAFETY: finish returns an owned value or an owned error, neither of use here.
        unsafe {
            let mut error = std::ptr::null_mut();
            let value =
                (gtk().webkit_web_view_evaluate_javascript_finish)(view, result, &mut error);
            take_error(error);
            if !value.is_null() {
                (gtk().g_object_unref)(value);
            }
            (gtk().gtk_clipboard_request_text)(clipboard(), copied, data);
        }
    }
    with(key, move |page| {
        let command = if cut { c"Cut" } else { c"Copy" };
        // Nothing selected copies nothing, and then old text must not replace what another
        // application copied. GTK only clears what it owns, so own it first.
        // SAFETY: GTK copies the text.
        unsafe {
            (gtk().gtk_clipboard_set_text)(clipboard(), c"".as_ptr(), 0);
            (gtk().gtk_clipboard_clear)(clipboard());
        }
        // SAFETY: The view is live.
        unsafe { (gtk().webkit_web_view_execute_editing_command)(page.view, command.as_ptr()) };
        // The page process answers the command a moment later. A script waits behind it.
        // SAFETY: after and then copied pass the reference on and release it.
        unsafe {
            (gtk().webkit_web_view_evaluate_javascript)(
                page.view,
                c"1".as_ptr(),
                -1,
                std::ptr::null(),
                std::ptr::null(),
                std::ptr::null_mut(),
                after,
                share(page),
            );
        }
    });
}

pub fn paste(key: Key, text: String) {
    with(key, move |page| {
        // SAFETY: GTK copies the text.
        unsafe {
            (gtk().gtk_clipboard_set_text)(clipboard(), c(&text).as_ptr(), -1);
            (gtk().webkit_web_view_execute_editing_command)(page.view, c"Paste".as_ptr());
        }
    });
}

// --- Composed text

/// GPUI talks to the system's input method. This context passes its text on, so that pages
/// see the composition events of a browser.
unsafe fn input_method() -> usize {
    unsafe extern "C" fn prepare(class: Ptr, _: Ptr) {
        // SAFETY: The places of get_preedit and notify_cursor_area in
        // WebKitInputMethodContextClass on 64-bit Linux.
        unsafe {
            class
                .cast::<u8>()
                .add(184)
                .cast::<*const c_void>()
                .write(preedit as *const c_void);
            class
                .cast::<u8>()
                .add(216)
                .cast::<*const c_void>()
                .write(cursor_area as *const c_void);
        }
    }
    INPUT_METHOD.with(|known| {
        if known.get() == 0 {
            let gtk = gtk();
            let mut parent = api::TypeQuery::default();
            // SAFETY: The sizes come from the parent, and nothing is added to it.
            unsafe {
                let base = (gtk.webkit_input_method_context_get_type)();
                (gtk.g_type_query)(base, &mut parent);
                known.set((gtk.g_type_register_static_simple)(
                    base,
                    c"GpuiInputMethodContext".as_ptr(),
                    parent.class_size,
                    Some(prepare),
                    parent.instance_size,
                    None,
                    0,
                ));
            }
        }
        known.get()
    })
}

unsafe extern "C" fn preedit(
    context: Ptr,
    text: *mut *mut c_char,
    underlines: *mut *mut GList,
    cursor: *mut c_uint,
) {
    // SAFETY: build stored the page; the out-parameters may be null, and WebKit frees the text.
    unsafe {
        let page = (gtk().g_object_get_data)(context, c"gpui-page".as_ptr());
        let composing = if page.is_null() {
            String::new()
        } else {
            shared(page).composing.borrow().clone()
        };
        if !text.is_null() {
            *text = (gtk().g_strdup)(c(&composing).as_ptr());
        }
        if !underlines.is_null() {
            *underlines = std::ptr::null_mut();
        }
        if !cursor.is_null() {
            *cursor = composing.chars().count() as c_uint;
        }
    }
}

unsafe extern "C" fn cursor_area(context: Ptr, x: c_int, y: c_int, width: c_int, height: c_int) {
    // SAFETY: As in preedit.
    unsafe {
        let page = (gtk().g_object_get_data)(context, c"gpui-page".as_ptr());
        if !page.is_null() {
            let page = shared(page);
            page.send(Event::Caret(page.logical([x, y, width, height])));
        }
    }
}

impl Page {
    /// From the widget's pixels to those of the window.
    fn logical(&self, area: [c_int; 4]) -> [f64; 4] {
        area.map(|side| f64::from(side) / self.zoom.get())
    }

    unsafe fn emit(&self, signal: &CStr) {
        // SAFETY: These signals have no arguments.
        unsafe { (gtk().g_signal_emit_by_name)(self.input, signal.as_ptr()) };
    }
}

/// Show unfinished text. Without text the composition was cancelled.
pub fn compose(key: Key, text: String) {
    with(key, move |page| {
        let empty = text.is_empty();
        let before = page.composing.replace(text);
        // SAFETY: The input context belongs to the view.
        unsafe {
            if before.is_empty() && !empty {
                page.emit(c"preedit-started");
            }
            page.emit(c"preedit-changed");
            if empty && !before.is_empty() {
                page.emit(c"preedit-finished");
            }
        }
    });
}

pub fn commit(key: Key, text: String) {
    with(key, move |page| {
        let composing = !page.composing.take().is_empty();
        // SAFETY: committed takes one string.
        unsafe {
            (gtk().g_signal_emit_by_name)(page.input, c"committed".as_ptr(), c(&text).as_ptr());
            if composing {
                page.emit(c"preedit-finished");
            }
        }
    });
}
