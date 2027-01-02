use super::{
    View, WindowGroup, apply_update, bridge, chord, fonts, image_media, image_provider, menu,
    web_view, weight::Weight, window_features,
};
use gpui::{
    ActivationPolicy, ActivityGuard, AnyElement, App, Bounds, ClipboardEntry, ClipboardItem,
    Context, Corners, CursorHideMode, ExternalPaths, PathPromptOptions, Pixels, PlatformDisplay,
    Point, PowerMode, PromptButton, PromptLevel, ResizeEdge, Subscription, Task, TextRenderingMode,
    ThermalState, Window, WindowAppearance, WindowButton, div, point, prelude::*, px, rgb, size,
};
use magnus::prelude::*;
use serde::Deserialize;
use serde_json::Value;
use std::num::NonZeroU16;
use std::path::{Path, PathBuf};
use std::{pin::Pin, task::Poll};

#[derive(Deserialize, PartialEq)]
pub(super) struct Identity {
    identifier: String,
    name: String,
}

impl Identity {
    pub(super) fn app_id(&self) -> String {
        self.identifier.clone()
    }
}

pub(super) fn configure(cx: &App, identity: &Identity, group: WindowGroup) {
    cx.set_app_identity(&identity.identifier, &identity.name);
    cx.on_system_notification_response(move |response, cx| {
        if group.failed() {
            return;
        }
        let Some((prefix, tag)) = response.tag.split_once(':') else {
            return;
        };
        let Ok(route) = prefix.parse::<u64>() else {
            return;
        };
        let id = response.action_id.as_ref().map(|v| v.as_str());
        let result = bridge().and_then(|module| {
            module
                .funcall::<_, _, magnus::Value>("dispatch_notification", (route, tag, id))
                .map_err(|e| e.to_string())
        });
        match result {
            Ok(_) => group.wake(cx),
            Err(message) => group.fail(message, cx),
        }
    });
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Level {
    Info,
    Warning,
    Critical,
}

#[derive(Deserialize)]
pub(super) struct Notice {
    text: String,
    level: Level,
}

impl Notice {
    pub(super) fn element(&self) -> AnyElement {
        let accent = match self.level {
            Level::Info => 0x265fa8,
            Level::Warning => 0x995000,
            Level::Critical => 0xb42318,
        };
        div()
            .absolute()
            .right(px(12.))
            .bottom(px(12.))
            .max_w(px(440.))
            .rounded(px(4.))
            .p(px(12.))
            .bg(rgb(0xffffff))
            .text_color(rgb(0x202124))
            .border_1()
            .border_color(rgb(accent))
            .child(self.text.clone())
            .into_any_element()
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum CursorHiding {
    Never,
    Typing,
    TypingAndAction,
}

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum Shade {
    Light,
    Dark,
}

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum Edge {
    Top,
    TopRight,
    Right,
    BottomRight,
    Bottom,
    BottomLeft,
    Left,
    TopLeft,
}

impl From<Edge> for ResizeEdge {
    fn from(edge: Edge) -> Self {
        match edge {
            Edge::Top => Self::Top,
            Edge::TopRight => Self::TopRight,
            Edge::Right => Self::Right,
            Edge::BottomRight => Self::BottomRight,
            Edge::Bottom => Self::Bottom,
            Edge::BottomLeft => Self::BottomLeft,
            Edge::Left => Self::Left,
            Edge::TopLeft => Self::TopLeft,
        }
    }
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
enum Command {
    WebLoad {
        page: u64,
        config: web_view::Config,
        source: web_view::Source,
    },
    WebAction {
        page: u64,
        action: web_view::Action,
    },
    WebCookies {
        ticket: u64,
        page: u64,
        config: web_view::Config,
    },
    WebSetCookie {
        ticket: u64,
        page: u64,
        config: web_view::Config,
        cookie: web_view::Cookie,
    },
    WebDeleteCookie {
        ticket: u64,
        page: u64,
        config: web_view::Config,
        cookie: web_view::Cookie,
    },
    WebClearData {
        ticket: u64,
        page: u64,
        config: web_view::Config,
    },
    WebScript {
        ticket: u64,
        page: u64,
        config: web_view::Config,
        script: String,
    },
    Environment {
        ticket: u64,
    },
    InputState {
        ticket: u64,
    },
    Platform {
        ticket: u64,
    },
    TextRendering {
        mode: TextSmoothing,
    },
    CheckCommand {
        command: String,
        checked: bool,
    },
    LoadFont {
        ticket: u64,
        paths: Vec<PathBuf>,
    },
    FontNames {
        ticket: u64,
    },
    WarmFonts {
        families: Vec<String>,
        weight: Weight,
        italic: fonts::Slant,
    },
    FontMetrics {
        ticket: u64,
        family: String,
        size: NonZeroU16,
        weight: Weight,
        italic: fonts::Slant,
    },
    MeasureText {
        ticket: u64,
        text: String,
        family: Option<String>,
        size: NonZeroU16,
        weight: Weight,
        italic: fonts::Slant,
    },
    CancelDrag,
    DragCursor {
        cursor: crate::style_details::Cursor,
    },
    WindowCursor {
        cursor: Option<crate::style_details::Cursor>,
    },
    StartMove,
    InputRegion {
        areas: Option<Vec<[u16; 4]>>,
    },
    Tabs {
        ticket: u64,
    },
    TabGroup {
        name: Option<String>,
    },
    SetSearchText {
        text: String,
    },
    SearchText {
        ticket: u64,
    },
    CopySelection {
        text: String,
    },
    PasteSelection {
        ticket: u64,
    },
    ReduceMotion {
        value: bool,
    },
    CursorHiding {
        mode: CursorHiding,
    },
    ForceAppearance {
        mode: Option<Shade>,
    },
    DockIcon {
        value: bool,
    },
    HideOtherApplications,
    ShowOtherApplications,
    ToggleBorderlessFullscreen,
    TitlebarDoubleClick,
    TitlebarVisible {
        value: bool,
    },
    TrafficLights {
        x: u16,
        y: u16,
    },
    Background {
        mode: window_features::Background,
    },
    StartResize {
        edge: Edge,
    },
    ShowWindowMenu {
        x: u16,
        y: u16,
    },
    Notification {
        tag: String,
        title: String,
        body: String,
        actions: Vec<(String, String)>,
    },
    DismissNotification {
        tag: String,
    },
    Title {
        text: String,
    },
    Edited {
        value: bool,
    },
    DocumentPath {
        path: Option<PathBuf>,
    },
    OpenPath {
        path: PathBuf,
    },
    AddRecentDocument {
        path: PathBuf,
    },
    RequestAttention,
    Bell,
    Activate,
    Maximize,
    Minimize,
    Resize {
        width: NonZeroU16,
        height: NonZeroU16,
    },
    DispatchAction {
        action: super::event_scope::ScopeAction,
    },
    HideApplication,
    ToggleFullscreen,
    Close,
    Quit,
    Reveal {
        path: PathBuf,
    },
    OpenUrl {
        url: String,
    },
    Copy {
        text: String,
        metadata: Option<String>,
    },
    PasteMetadata {
        ticket: u64,
    },
    WindowState {
        ticket: u64,
    },
    RestoreWindowState {
        state: String,
    },
    Decorations {
        mode: window_features::Decorations,
    },
    ClientInset {
        value: u16,
    },
    ClientCorners {
        radii: [u16; 4],
    },
    ExclusiveZone {
        value: i32,
    },
    CopyImage {
        bytes: String,
    },
    Paste {
        ticket: u64,
    },
    PasteImage {
        ticket: u64,
    },
    PastePaths {
        ticket: u64,
    },
    PreventSleep {
        ticket: u64,
        reason: String,
    },
    AllowSleep,
    WindowInfo {
        ticket: u64,
    },
    Displays {
        ticket: u64,
    },
    PreviewFile {
        path: PathBuf,
    },
    ShowCharacterPalette,
    MergeWindows,
    MoveTabToNewWindow,
    ToggleTabOverview,
    StoreCredential {
        ticket: u64,
        url: String,
        username: String,
        secret: String,
        replace: bool,
    },
    ReadCredential {
        ticket: u64,
        url: String,
    },
    DeleteCredential {
        ticket: u64,
        url: String,
    },
    RegisterUrlScheme {
        ticket: u64,
        scheme: String,
    },
    SystemStatus {
        ticket: u64,
    },
    ChoosePaths {
        ticket: u64,
        files: bool,
        directories: bool,
        multiple: bool,
        prompt: Option<String>,
    },
    SavePath {
        ticket: u64,
        directory: PathBuf,
        name: Option<String>,
    },
    Prompt {
        ticket: u64,
        level: Level,
        message: String,
        detail: Option<String>,
        buttons: Vec<String>,
        default: Option<usize>,
        cancel: Option<usize>,
    },
}

pub(super) fn validate(ruby: &magnus::Ruby, commands: Vec<String>) -> Result<(), magnus::Error> {
    for command in commands {
        serde_json::from_str::<Command>(&command)
            .map_err(|error| magnus::Error::new(ruby.exception_arg_error(), error.to_string()))?;
    }
    Ok(())
}

fn path_text(path: &Path) -> Result<String, String> {
    path.to_str()
        .map(str::to_owned)
        .ok_or_else(|| "file name is not valid UTF-8".to_owned())
}

fn system_status(cx: &App) -> Value {
    let power = match cx.power_mode() {
        PowerMode::Unknown => "unknown",
        PowerMode::LowPower => "low_power",
        PowerMode::Balanced => "balanced",
        PowerMode::HighPower => "high_power",
    };
    let thermal = match cx.thermal_state() {
        ThermalState::Nominal => "nominal",
        ThermalState::Fair => "fair",
        ThermalState::Serious => "serious",
        ThermalState::Critical => "critical",
    };
    Value::from(vec![power, thermal])
}

#[derive(Default)]
enum Awake {
    #[default]
    Released,
    Pending {
        request: Task<gpui::Result<ActivityGuard>>,
        _waiter: Task<()>,
    },
    Held {
        _guard: ActivityGuard,
    },
}

/// What a window holds from the system. Dropping the view releases all of it at
/// once; the event loop may stop before a canceled task gets another turn.
#[derive(Default)]
pub(super) struct Services {
    awake: Awake,
    pub(super) events: Vec<Subscription>,
    pub(super) intercept: Option<Subscription>,
    pub(super) chords: chord::Chords,
    pub(super) cursor: Option<gpui::CursorStyle>,
}

fn keep_awake(
    view: &mut View,
    ticket: u64,
    reason: &str,
    cx: &Context<View>,
) -> Result<(), String> {
    view.services.awake = Awake::Released;
    let mut request = cx.prevent_idle_sleep(reason);
    let mut now = std::task::Context::from_waker(std::task::Waker::noop());
    if let Poll::Ready(result) = Pin::new(&mut request).poll(&mut now) {
        let granted = result.is_ok();
        view.services.hold(result.ok());
        return reply(view.route, ticket, Ok(Value::from(granted)));
    }
    let waiter = cx.spawn(async move |weak, cx| {
        // Poll the request where the view keeps it. If this task owned it, a stopped
        // event loop would never drop it and a late grant would stay active.
        let result = std::future::poll_fn(|task| {
            cx.update(|cx| {
                let Some(view) = weak.upgrade() else {
                    return Poll::Ready(None);
                };
                view.update(cx, |view, _| match &mut view.services.awake {
                    Awake::Pending { request, .. } => Pin::new(request).poll(task).map(Some),
                    _ => Poll::Ready(None),
                })
            })
        });
        let Some(result) = result.await else {
            return;
        };
        cx.update(|cx| {
            if let Some(view) = weak.upgrade() {
                view.update(cx, |view, cx| {
                    let granted = result.is_ok();
                    view.services.hold(result.ok());
                    view.finish_reply(ticket, Ok(Value::from(granted)), cx);
                });
            }
        });
    });
    view.services.awake = Awake::Pending {
        request,
        _waiter: waiter,
    };
    Ok(())
}

impl Services {
    fn hold(&mut self, guard: Option<ActivityGuard>) {
        self.awake = guard.map_or(Awake::Released, |guard| Awake::Held { _guard: guard });
    }
}

pub(super) fn appearance(window: &Window) -> &'static str {
    match window.appearance() {
        WindowAppearance::Light | WindowAppearance::VibrantLight => "light",
        WindowAppearance::Dark | WindowAppearance::VibrantDark => "dark",
    }
}

fn pixels(bounds: Bounds<Pixels>) -> [i32; 4] {
    [
        bounds.origin.x,
        bounds.origin.y,
        bounds.size.width,
        bounds.size.height,
    ]
    .map(|value| f32::from(value).round() as i32)
}

fn window_info(window: &Window, cx: &App) -> Value {
    let current = pixels(window.bounds());
    let special = window.is_maximized() || window.is_fullscreen() || window.is_simple_fullscreen();
    // X11, and macOS for a zoomed window, answer with the current bounds. That is no place to return to.
    let restore =
        Some(pixels(window.window_bounds().get_bounds())).filter(|&old| !special || old != current);
    // Only an ordinary window has space around it for a shadow.
    let inner = if special {
        current
    } else {
        pixels(window.inner_window_bounds().get_bounds())
    };
    let (decorations, tiled) = match window.window_decorations() {
        gpui::Decorations::Server => ("server", Vec::new()),
        gpui::Decorations::Client { tiling } => (
            "client",
            [
                (tiling.top, "top"),
                (tiling.right, "right"),
                (tiling.bottom, "bottom"),
                (tiling.left, "left"),
            ]
            .into_iter()
            .filter_map(|(touches, edge)| touches.then_some(edge))
            .collect(),
        ),
    };
    let [x, y, width, height] = pixels(window.bounds());
    let current = window.display(cx).map(|display| display.id());
    let display = cx
        .displays()
        .iter()
        .position(|display| Some(display.id()) == current);
    serde_json::json!({
        "x": x, "y": y, "width": width, "height": height,
        "scale_factor": window.scale_factor(), "display": display,
        "active": window.is_window_active(), "fullscreen": window.is_fullscreen(),
        "maximized": window.is_maximized(), "appearance": appearance(window),
        "refresh_rate": window.refresh_interval(cx).map(|frame| 1. / frame.as_secs_f64()),
        "tab_bar": window.tab_bar_visible(), "prompting": window.has_active_prompt(),
        "accessible": window.is_a11y_active(), "borderless": window.is_simple_fullscreen(),
        "restore": restore, "inner": inner,
        "decorations": decorations, "tiled": tiled,
    })
}

/// X11 gives every display the same empty identifier, which identifies nothing.
pub(super) fn display_uuid(display: &dyn PlatformDisplay) -> Option<String> {
    let uuid = display.uuid().ok()?.to_string();
    uuid.contains(|digit| !matches!(digit, '0' | '-'))
        .then_some(uuid)
}

fn displays(cx: &App) -> Value {
    let primary = cx.primary_display().map(|display| display.id());
    cx.displays()
        .iter()
        .enumerate()
        .map(|(index, display)| {
            let [x, y, width, height] = pixels(display.bounds());
            serde_json::json!({
                "index": index, "primary": Some(display.id()) == primary,
                "x": x, "y": y, "width": width, "height": height,
                "visible": pixels(display.visible_bounds()),
                "uuid": display_uuid(display.as_ref()),
            })
        })
        .collect()
}

// Each buffer exists on one platform only; the others ignore writes and read nothing.
#[cfg_attr(not(target_os = "macos"), allow(unused_variables))]
fn write_search_text(text: String, cx: &App) {
    #[cfg(target_os = "macos")]
    cx.write_to_find_pasteboard(ClipboardItem::new_string(text));
}

#[cfg_attr(not(target_os = "macos"), allow(unused_variables))]
fn read_search_text(cx: &App) -> Option<String> {
    #[cfg(target_os = "macos")]
    return cx.read_from_find_pasteboard().and_then(|item| item.text());
    #[cfg(not(target_os = "macos"))]
    None
}

#[cfg_attr(not(target_os = "linux"), allow(unused_variables))]
fn write_selection(text: String, cx: &App) {
    #[cfg(target_os = "linux")]
    cx.write_to_primary(ClipboardItem::new_string(text));
}

#[cfg_attr(not(target_os = "linux"), allow(unused_variables))]
fn read_selection(cx: &App) -> Option<String> {
    #[cfg(target_os = "linux")]
    return cx.read_from_primary().and_then(|item| item.text());
    #[cfg(not(target_os = "linux"))]
    None
}

#[cfg_attr(not(target_os = "macos"), allow(unused_variables))]
fn set_titlebar_visible(visible: bool, window: &Window) {
    #[cfg(target_os = "macos")]
    window.set_native_titlebar_visibility(visible);
}

#[cfg_attr(not(target_os = "macos"), allow(unused_variables))]
fn set_traffic_lights(x: u16, y: u16, window: &Window) {
    #[cfg(target_os = "macos")]
    window.set_traffic_light_position(offset(x, y));
}

fn offset(x: u16, y: u16) -> Point<Pixels> {
    point(px(f32::from(x)), px(f32::from(y)))
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum TextSmoothing {
    PlatformDefault,
    Subpixel,
    Grayscale,
}

/// AppKit gives Return to the first button, whatever its role. Show the default button
/// first there. Without a default, and on other systems, the caller's order stays.
pub(super) fn button_order(
    count: usize,
    default: Option<usize>,
    cancel: Option<usize>,
) -> Vec<usize> {
    let mut order: Vec<usize> = (0..count).collect();
    if cfg!(target_os = "macos") && default.is_some() {
        order.sort_by_key(|index| match Some(*index) {
            index if index == default => 0,
            index if index == cancel && cancel == Some(0) => 2,
            _ => 1,
        });
    }
    order
}

fn input_state(chords: &chord::Chords, window: &Window, cx: &App) -> Value {
    let pointer = window.mouse_position();
    let held = window.modifiers();
    let mut pending: Vec<String> = window
        .pending_input_keystrokes()
        .unwrap_or_default()
        .iter()
        .map(|stroke| stroke.unparse(cx.platform_info().os))
        .collect();
    pending.extend(chords.names());
    serde_json::json!({
        "x": f32::from(pointer.x).round() as i32, "y": f32::from(pointer.y).round() as i32,
        "shift": held.shift, "alt": held.alt, "control": held.control, "platform": held.platform,
        "capslock": window.capslock().on, "keyboard": window.last_input_was_keyboard(),
        "hovered": window.is_window_hovered(), "dragging": cx.has_active_drag(),
        "pending_keys": pending,
    })
}

fn platform(window: &Window, cx: &App) -> Value {
    let names = |side: &[Option<WindowButton>]| -> Vec<&'static str> {
        side.iter()
            .flatten()
            .map(|button| match button {
                WindowButton::Minimize => "minimize",
                WindowButton::Maximize => "maximize",
                WindowButton::Close => "close",
            })
            .collect()
    };
    let buttons = cx.button_layout().map(
        |layout| serde_json::json!({ "left": names(&layout.left), "right": names(&layout.right) }),
    );
    let controls = window.window_controls();
    let controls: Vec<&str> = [
        ("fullscreen", controls.fullscreen),
        ("maximize", controls.maximize),
        ("minimize", controls.minimize),
        ("window_menu", controls.window_menu),
    ]
    .into_iter()
    .filter_map(|(name, available)| available.then_some(name))
    .collect();
    let gpu = window.gpu_specs();
    let compositor = Some(cx.compositor_name()).filter(|name| !name.is_empty());
    serde_json::json!({
        "os": std::env::consts::OS, "compositor": compositor,
        "auto_hide_scrollbars": cx.should_auto_hide_scrollbars(),
        "mixed_paths": cx.can_select_mixed_files_and_dirs(),
        "text_rendering": match cx.text_rendering_mode() {
            TextRenderingMode::PlatformDefault => "platform_default",
            TextRenderingMode::Subpixel => "subpixel",
            TextRenderingMode::Grayscale => "grayscale",
        },
        "window_controls": controls, "buttons": buttons,
        "gpu": gpu.as_ref().map(|gpu| &gpu.device_name),
        "gpu_driver": gpu.as_ref().map(|gpu| format!("{} {}", gpu.driver_name, gpu.driver_info)),
        "software_rendering": gpu.as_ref().is_some_and(|gpu| gpu.is_software_emulated),
    })
}

#[cfg_attr(not(target_os = "macos"), allow(unused_variables))]
fn tab_titles(window: &Window) -> Option<Vec<String>> {
    #[cfg(target_os = "macos")]
    return window
        .tabbed_windows()
        .map(|tabs| tabs.iter().map(|tab| tab.title.to_string()).collect());
    #[cfg(not(target_os = "macos"))]
    None
}

#[cfg_attr(not(target_os = "macos"), allow(unused_variables))]
fn set_tab_group(name: Option<String>, window: &Window) {
    #[cfg(target_os = "macos")]
    window.set_tabbing_identifier(name);
}

/// Store a credential only if none exists. Never fall back to replacing it.
#[cfg_attr(not(target_os = "macos"), allow(unused_variables))]
fn store_new_credential(url: &str, username: &str, secret: &[u8], cx: &App) -> Task<Value> {
    #[cfg(target_os = "macos")]
    {
        let pending = cx.write_credentials_if_not_exists(url, username, secret);
        cx.background_executor().spawn(async move {
            match pending.await {
                Ok(true) => Value::Null,
                Ok(false) => "a credential already exists".into(),
                Err(error) => error.to_string().into(),
            }
        })
    }
    #[cfg(not(target_os = "macos"))]
    Task::ready("storing without replacement is supported on macOS only".into())
}

fn environment(cx: &App) -> Value {
    let layout = cx.keyboard_layout();
    serde_json::json!({
        "keyboard_layout": layout.id(), "keyboard_name": layout.name(),
        "text_scale": cx.text_scale_factor(), "reduce_motion": cx.reduce_motion(),
    })
}

fn encode_hex(bytes: &[u8]) -> String {
    const DIGITS: &[u8; 16] = b"0123456789abcdef";
    let digit = |nibble: u8| char::from(DIGITS[usize::from(nibble)]);
    bytes
        .iter()
        .flat_map(|byte| [digit(byte >> 4), digit(byte & 15)])
        .collect()
}

pub(super) fn credential_reply<E: std::fmt::Display>(
    result: Result<Option<(String, Vec<u8>)>, E>,
) -> Value {
    match result {
        Ok(Some((username, secret))) => serde_json::json!([username, encode_hex(&secret), null]),
        Ok(None) => serde_json::json!([null, null, null]),
        Err(error) => serde_json::json!([null, null, error.to_string()]),
    }
}

fn failure_reason<E: std::fmt::Display>(result: Result<(), E>) -> Value {
    Value::from(result.err().map(|error| error.to_string()))
}

fn clipboard_image(entries: &[ClipboardEntry]) -> Option<String> {
    entries.iter().find_map(|entry| match entry {
        // Skip oversized data before encoding it. Ruby can only display these formats.
        ClipboardEntry::Image(image) if image.bytes.len() <= 4_194_304 => {
            let hex = encode_hex(&image.bytes);
            image_media::encoded(&hex).is_ok().then_some(hex)
        }
        _ => None,
    })
}

fn clipboard_paths(entries: &[ClipboardEntry]) -> Result<Value, String> {
    let paths = entries.iter().find_map(|entry| match entry {
        ClipboardEntry::ExternalPaths(paths) if !paths.paths().is_empty() => Some(paths.paths()),
        _ => None,
    });
    let texts = paths.map(|paths| {
        paths
            .iter()
            .map(|path| path_text(path))
            .collect::<Result<Vec<_>, _>>()
    });
    Ok(Value::from(texts.transpose()?))
}

fn reply(route: u64, ticket: u64, result: Result<Value, String>) -> Result<(), String> {
    let (json, error) = match result {
        Ok(value) => (value.to_string(), None),
        Err(message) => ("null".into(), Some(message)),
    };
    bridge()?
        .funcall::<_, _, magnus::Value>("dispatch_desktop", (route, ticket, json, error))
        .map_err(|e| e.to_string())?;
    Ok(())
}

// The receiver owns no Ruby values. A dismissed window drops its callbacks;
// late results never obtain a reference to another view.
fn resolve(
    ticket: u64,
    pending: impl Future<Output = Result<Value, String>> + 'static,
    cx: &Context<View>,
) {
    cx.spawn(async move |weak, cx| {
        let result = pending.await;
        cx.update(|cx| {
            if let Some(view) = weak.upgrade() {
                view.update(cx, |view, cx| view.finish_reply(ticket, result, cx));
            }
        });
    })
    .detach();
}

impl View {
    pub(super) fn finish_reply(&self, ticket: u64, result: Result<Value, String>, cx: &mut App) {
        if self.failure.failed() {
            return;
        }
        match reply(self.route, ticket, result) {
            Ok(()) => self.failure.wake(cx),
            Err(message) => self.failure.fail(message, cx),
        }
    }
}

impl Command {
    fn run(
        self,
        view: &mut View,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> Result<(), String> {
        match self {
            Self::WebLoad {
                page,
                config,
                source,
            } => web_view::load(page, &config, &source, window, cx),
            Self::WebAction { page, action } => web_view::act(view.route, page, action, cx),
            Self::WebCookies {
                ticket,
                page,
                config,
            } => web_view::ask(ticket, page, &config, web_view::Ask::Cookies, window, cx),
            Self::WebSetCookie {
                ticket,
                page,
                config,
                cookie,
            } => web_view::ask(
                ticket,
                page,
                &config,
                web_view::Ask::SetCookie(cookie),
                window,
                cx,
            ),
            Self::WebDeleteCookie {
                ticket,
                page,
                config,
                cookie,
            } => web_view::ask(
                ticket,
                page,
                &config,
                web_view::Ask::DeleteCookie(cookie),
                window,
                cx,
            ),
            Self::WebClearData {
                ticket,
                page,
                config,
            } => web_view::ask(ticket, page, &config, web_view::Ask::ClearData, window, cx),
            Self::WebScript {
                ticket,
                page,
                config,
                script,
            } => web_view::ask(
                ticket,
                page,
                &config,
                web_view::Ask::Script(script),
                window,
                cx,
            ),
            Self::Environment { ticket } => reply(view.route, ticket, Ok(environment(cx)))?,
            Self::SetSearchText { text } => write_search_text(text, cx),
            Self::SearchText { ticket } => {
                reply(view.route, ticket, Ok(Value::from(read_search_text(cx))))?;
            }
            Self::InputState { ticket } => {
                reply(
                    view.route,
                    ticket,
                    Ok(input_state(&view.services.chords, window, cx)),
                )?;
            }
            Self::Platform { ticket } => reply(view.route, ticket, Ok(platform(window, cx)))?,
            Self::CheckCommand { command, checked } => menu::check(&command, checked, cx)?,
            Self::TextRendering { mode } => {
                cx.set_text_rendering_mode(match mode {
                    TextSmoothing::PlatformDefault => TextRenderingMode::PlatformDefault,
                    TextSmoothing::Subpixel => TextRenderingMode::Subpixel,
                    TextSmoothing::Grayscale => TextRenderingMode::Grayscale,
                });
                // GPUI only stores the mode; idle windows would keep the old text.
                cx.refresh_windows();
            }
            Self::LoadFont { ticket, paths } => {
                // A large file on a slow disk must not stop the windows.
                let files = cx
                    .background_executor()
                    .spawn(async move { fonts::read_all(&paths) });
                let app = cx.to_async();
                let loaded = async move {
                    let added = match files.await {
                        Ok(files) => app.update(|cx| fonts::add(files, cx)),
                        Err(reason) => Err(reason),
                    };
                    Ok(added.map_or_else(Value::from, Value::from))
                };
                resolve(ticket, loaded, cx);
            }
            Self::FontNames { ticket } => {
                let names = cx.text_system().all_font_names();
                reply(view.route, ticket, Ok(names.into()))?;
            }
            Self::WarmFonts {
                families,
                weight,
                italic,
            } => fonts::warm(families, weight, italic, cx),
            Self::FontMetrics {
                ticket,
                family,
                size,
                weight,
                italic,
            } => {
                let found = fonts::metrics(&family, size, weight, italic, cx);
                reply(view.route, ticket, Ok(found))?;
            }
            Self::MeasureText {
                ticket,
                text,
                family,
                size,
                weight,
                italic,
            } => {
                let line = fonts::Line {
                    text,
                    size,
                    family,
                    weight,
                    italic,
                };
                reply(view.route, ticket, Ok(fonts::measure(line, window)))?;
            }
            Self::DragCursor { cursor } => {
                // Without a drag there is no cursor to change.
                cx.set_active_drag_cursor_style(cursor.into(), window);
            }
            Self::WindowCursor { cursor } => {
                view.services.cursor = cursor.map(Into::into);
                cx.notify();
            }
            Self::CancelDrag => {
                cx.stop_active_drag(window);
            }
            Self::StartMove => window.start_window_move(),
            Self::InputRegion { areas } => {
                let areas: Option<Vec<Bounds<Pixels>>> = areas.map(|areas| {
                    areas
                        .into_iter()
                        .map(|[x, y, width, height]| {
                            Bounds::new(
                                offset(x, y),
                                size(px(f32::from(width)), px(f32::from(height))),
                            )
                        })
                        .collect()
                });
                window.set_input_region(areas.as_deref());
            }
            Self::Tabs { ticket } => {
                reply(view.route, ticket, Ok(Value::from(tab_titles(window))))?;
            }
            Self::TabGroup { name } => set_tab_group(name, window),
            Self::CopySelection { text } => write_selection(text, cx),
            Self::PasteSelection { ticket } => {
                reply(view.route, ticket, Ok(Value::from(read_selection(cx))))?;
            }
            Self::ReduceMotion { value } => cx.set_reduce_motion(value),
            Self::CursorHiding { mode } => cx.set_cursor_hide_mode(match mode {
                CursorHiding::Never => CursorHideMode::Never,
                CursorHiding::Typing => CursorHideMode::OnTyping,
                CursorHiding::TypingAndAction => CursorHideMode::OnTypingAndAction,
            }),
            Self::ForceAppearance { mode } => {
                cx.set_window_appearance(mode.map(|mode| match mode {
                    Shade::Light => WindowAppearance::Light,
                    Shade::Dark => WindowAppearance::Dark,
                }))
            }
            Self::DockIcon { value } => {
                cx.set_activation_policy(if value {
                    ActivationPolicy::Regular
                } else {
                    ActivationPolicy::Accessory
                });
                if value {
                    // The menu bar can stay missing until the application is activated.
                    cx.activate(true);
                }
            }
            Self::HideOtherApplications | Self::ShowOtherApplications
                if !window_features::TEMPORARY_HIDE =>
            {
                return Err("hiding other applications requires macOS".into());
            }
            Self::HideOtherApplications => cx.hide_other_apps(),
            Self::ShowOtherApplications => cx.unhide_other_apps(),
            Self::ToggleBorderlessFullscreen => window.toggle_simple_fullscreen(),
            Self::TitlebarDoubleClick => window.titlebar_double_click(),
            Self::TitlebarVisible { value } => set_titlebar_visible(value, window),
            Self::TrafficLights { x, y } => set_traffic_lights(x, y, window),
            Self::Background { mode } => window.set_background_appearance(mode.native()),
            Self::StartResize { edge } => window.start_window_resize(edge.into()),
            Self::ShowWindowMenu { x, y } => window.show_window_menu(offset(x, y)),
            Self::Title { text } => window.set_window_title(&text),
            Self::Edited { value } => window.set_window_edited(value),
            Self::DocumentPath { path } => window.set_document_path(path.as_deref()),
            Self::OpenPath { path } => cx.open_with_system(&path),
            Self::AddRecentDocument { path } => cx.add_recent_document(&path),
            Self::RequestAttention => window.request_attention(),
            Self::Bell => window.play_system_bell(),
            Self::Activate => window.activate_window(),
            Self::Maximize if !window.is_maximized() => window.zoom_window(),
            Self::Maximize => {}
            Self::Minimize => window.minimize_window(),
            Self::Resize { width, height } => window.resize(size(
                px(f32::from(width.get())),
                px(f32::from(height.get())),
            )),
            Self::DispatchAction { action } => window.dispatch_action(Box::new(action), cx),
            Self::HideApplication => {
                if !window_features::TEMPORARY_HIDE {
                    return Err("temporary application hiding requires macOS".into());
                }
                // The originating window can close while another window is still hidden.
                window_features::after_hide(cx, |cx| cx.activate(false));
                cx.hide();
            }
            Self::ToggleFullscreen => window.toggle_fullscreen(),
            Self::Close => window.remove_window(),
            Self::Quit => view.failure.clone().quit(cx),
            Self::Reveal { path } => cx.reveal_path(&path),
            Self::OpenUrl { url } => cx.open_url(&url),
            Self::Copy { text, metadata } => cx.write_to_clipboard(match metadata {
                Some(note) => ClipboardItem::new_string_with_metadata(text, note),
                None => ClipboardItem::new_string(text),
            }),
            Self::PasteMetadata { ticket } => {
                let note = cx
                    .read_from_clipboard()
                    .and_then(|item| item.metadata().cloned());
                reply(view.route, ticket, Ok(note.into()))?;
            }
            Self::WindowState { ticket } => {
                let state = window.native_window_state().map(|bytes| encode_hex(&bytes));
                reply(view.route, ticket, Ok(state.into()))?;
            }
            Self::RestoreWindowState { state } => {
                let state =
                    image_provider::decode_hex(&state).map_err(|_| "invalid window state")?;
                window.restore_native_window_state(&state);
                // The system can resize the window inside that call, while GPUI is busy
                // and drops the news. Look again once this view is free.
                window.defer(cx, |window, cx| window.bounds_changed(cx));
            }
            Self::Decorations { mode } => window.request_decorations(mode.native()),
            Self::ClientInset { value } => window.set_client_inset(px(value.into())),
            Self::ClientCorners { radii } => {
                let [top_left, top_right, bottom_right, bottom_left] =
                    radii.map(|radius| px(radius.into()));
                window.set_client_corner_radii(Corners {
                    top_left,
                    top_right,
                    bottom_right,
                    bottom_left,
                });
            }
            Self::ExclusiveZone { value } => window.set_exclusive_zone(px(value as f32)),
            Self::Notification {
                tag,
                title,
                body,
                actions,
            } => {
                cx.show_system_notification(gpui::SystemNotification {
                    tag: format!("{}:{tag}", view.route).into(),
                    title: title.into(),
                    body: body.into(),
                    actions: actions
                        .into_iter()
                        .map(|(id, label)| gpui::SystemNotificationAction {
                            id: id.into(),
                            label: label.into(),
                        })
                        .collect(),
                });
            }
            Self::DismissNotification { tag } => {
                cx.dismiss_system_notification(&format!("{}:{tag}", view.route))
                    .detach();
            }
            Self::CopyImage { bytes } => {
                let image = image_media::encoded(&bytes)?;
                // Clipboards have no name for these, and Windows would drop them silently.
                if matches!(
                    image.format,
                    gpui::ImageFormat::Ico | gpui::ImageFormat::Pnm
                ) {
                    match image_provider::to_png(&image.bytes) {
                        Ok(png) => cx.write_to_clipboard(ClipboardItem::new_image(
                            &gpui::Image::from_bytes(gpui::ImageFormat::Png, png),
                        )),
                        Err(reason) => eprintln!("GPUI copied image: {reason}"),
                    }
                } else {
                    cx.write_to_clipboard(ClipboardItem::new_image(image.as_ref()));
                }
            }
            Self::PasteImage { ticket } => {
                let item = cx.read_from_clipboard();
                let hex = item.and_then(|item| clipboard_image(item.entries()));
                reply(view.route, ticket, Ok(Value::from(hex)))?;
            }
            Self::PastePaths { ticket } => {
                let item = cx.read_from_clipboard();
                let paths = item.map_or(Ok(Value::Null), |item| clipboard_paths(item.entries()));
                reply(view.route, ticket, paths)?;
            }
            Self::PreventSleep { ticket, reason } => {
                keep_awake(view, ticket, &reason, cx)?;
            }
            Self::AllowSleep => view.services.awake = Awake::Released,
            Self::WindowInfo { ticket } => {
                reply(view.route, ticket, Ok(window_info(window, cx)))?;
            }
            Self::Displays { ticket } => reply(view.route, ticket, Ok(displays(cx)))?,
            Self::PreviewFile { path } => window.preview_file(&path, &gpui::NoAction),
            Self::ShowCharacterPalette => window.show_character_palette(),
            Self::MergeWindows => window.merge_all_windows(),
            Self::MoveTabToNewWindow => window.move_tab_to_new_window(),
            Self::ToggleTabOverview => window.toggle_window_tab_overview(),
            Self::StoreCredential {
                ticket,
                url,
                username,
                secret,
                replace,
            } => {
                let secret = image_provider::decode_hex(&secret).map_err(|_| "invalid secret")?;
                if !replace {
                    let pending = store_new_credential(&url, &username, &secret, cx);
                    resolve(ticket, async move { Ok(pending.await) }, cx);
                    return Ok(());
                }
                let pending = cx.write_credentials(&url, &username, &secret);
                resolve(ticket, async move { Ok(failure_reason(pending.await)) }, cx);
            }
            Self::ReadCredential { ticket, url } => {
                let pending = cx.read_credentials(&url);
                resolve(
                    ticket,
                    async move { Ok(credential_reply(pending.await)) },
                    cx,
                );
            }
            Self::DeleteCredential { ticket, url } => {
                let pending = cx.delete_credentials(&url);
                resolve(ticket, async move { Ok(failure_reason(pending.await)) }, cx);
            }
            Self::RegisterUrlScheme { ticket, scheme } => {
                let pending = cx.register_url_scheme(&scheme);
                resolve(ticket, async move { Ok(failure_reason(pending.await)) }, cx);
            }
            Self::SystemStatus { ticket } => reply(view.route, ticket, Ok(system_status(cx)))?,
            Self::Paste { ticket } => {
                let value = cx.read_from_clipboard().and_then(|item| item.text());
                reply(view.route, ticket, Ok(Value::from(value)))?;
            }
            Self::ChoosePaths {
                ticket,
                files,
                directories,
                multiple,
                prompt,
            } => {
                let receiver = cx.prompt_for_paths(PathPromptOptions {
                    files,
                    directories,
                    multiple,
                    prompt: prompt.map(Into::into),
                });
                resolve(
                    ticket,
                    async move {
                        let paths = receiver
                            .await
                            .map_err(|e| e.to_string())?
                            .map_err(|e| e.to_string())?;
                        let Some(paths) = paths else {
                            return Ok(Value::Null);
                        };
                        let values = paths
                            .iter()
                            .map(|p| path_text(p))
                            .collect::<Result<Vec<_>, _>>()?;
                        Ok(Value::from(values))
                    },
                    cx,
                );
            }
            Self::SavePath {
                ticket,
                directory,
                name,
            } => {
                let receiver = cx.prompt_for_new_path(&directory, name.as_deref());
                resolve(
                    ticket,
                    async move {
                        let path = receiver
                            .await
                            .map_err(|e| e.to_string())?
                            .map_err(|e| e.to_string())?;
                        Ok(Value::from(path.as_deref().map(path_text).transpose()?))
                    },
                    cx,
                );
            }
            Self::Prompt {
                ticket,
                level,
                message,
                detail,
                buttons,
                default,
                cancel,
            } => {
                let level = match level {
                    Level::Info => PromptLevel::Info,
                    Level::Warning => PromptLevel::Warning,
                    Level::Critical => PromptLevel::Critical,
                };
                let order = button_order(buttons.len(), default, cancel);
                let answers: Vec<PromptButton> = order
                    .iter()
                    .map(|&index| {
                        let title = &buttons[index];
                        let label = || title.clone().into();
                        if default == Some(index) {
                            PromptButton::Ok(label())
                        } else if cancel == Some(index) {
                            PromptButton::Cancel(label())
                        } else if cancel.is_some() && title.eq_ignore_ascii_case("cancel") {
                            PromptButton::Other(label())
                        } else {
                            // GPUI recognizes the plain titles OK and Cancel.
                            title.as_str().into()
                        }
                    })
                    .collect();
                let result = window.prompt(level, &message, detail.as_deref(), &answers, cx);
                resolve(
                    ticket,
                    async move {
                        Ok(Value::from(
                            result
                                .await
                                .ok()
                                .and_then(|shown| order.get(shown).copied()),
                        ))
                    },
                    cx,
                );
            }
        }
        Ok(())
    }
}

pub(super) fn execute(effects: Vec<(u64, String)>, cx: &mut App) -> Result<(), String> {
    for (route, json) in effects {
        let Some(handle) = cx
            .windows()
            .into_iter()
            .find(|w| w.window_id().as_u64() == route)
        else {
            continue;
        };
        let view = handle
            .downcast::<View>()
            .ok_or("unexpected command target")?;
        let command: Command = serde_json::from_str(&json).map_err(|e| e.to_string())?;
        view.update(cx, |view, window, cx| command.run(view, window, cx))
            .map_err(|e| e.to_string())??;
    }
    Ok(())
}

pub(super) fn files(
    id: usize,
    track_exit: bool,
    child: AnyElement,
    cx: &Context<View>,
) -> AnyElement {
    div()
        .id(("file-drop", id))
        .when(track_exit, |el| {
            el.on_file_drop_exit(
                cx.listener(move |view, _: &gpui::FileDropEvent, window, cx| {
                    if view.failure.failed() {
                        return;
                    }
                    let result = bridge().and_then(|module| {
                        let json: String = module
                            .funcall("dispatch_drag", (view.route, "exit", id))
                            .map_err(|e| e.to_string())?;
                        apply_update(&mut view.root, &json)
                    });
                    view.apply_result(result, window, cx);
                }),
            )
        })
        .child(child)
        .on_drop(cx.listener(move |view, paths: &ExternalPaths, window, cx| {
            if view.failure.failed() {
                return;
            }
            cx.stop_propagation();
            let result = receive_files(view, id, paths.paths());
            view.apply_result(result, window, cx);
        }))
        .into_any_element()
}

pub(super) fn receive_files(view: &mut View, id: usize, paths: &[PathBuf]) -> Result<(), String> {
    if !(1..=1024).contains(&paths.len()) {
        return Err("expected 1..1024 dropped paths".into());
    }
    let strings = paths
        .iter()
        .map(|p| path_text(p))
        .collect::<Result<Vec<_>, _>>()?;
    let update: String = bridge()?
        .funcall("dispatch_files", (view.route, id, strings))
        .map_err(|e| e.to_string())?;
    apply_update(&mut view.root, &update)
}
