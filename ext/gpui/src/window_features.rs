use gpui::{
    AnyElement, App, Bounds, Pixels, Point, Window, WindowBackgroundAppearance, WindowBounds,
    WindowDecorations, WindowKind, WindowOptions, div, point, prelude::*, px, size,
};
use serde::{Deserialize, Deserializer, de::Error};
use std::num::{NonZeroU16, NonZeroU64};
use std::time::Duration;

pub(super) const TEMPORARY_HIDE: bool = cfg!(all(target_os = "macos", feature = "host-windows"));

pub(super) fn after_hide(cx: &App, restore: impl FnOnce(&mut App) + 'static) {
    cx.spawn(async move |cx| {
        cx.background_executor().timer(Duration::from_secs(3)).await;
        cx.update(restore);
    })
    .detach();
}

pub(super) fn reveal_window(window: &Window, cx: &App, group: super::WindowGroup) {
    let handle = window.window_handle();
    after_hide(cx, move |cx| {
        // A closed window must not be recreated or replaced by another active window.
        if group.failed()
            || !cx
                .windows()
                .iter()
                .any(|w| w.window_id() == handle.window_id())
        {
            return;
        }
        if let Err(error) = handle.update(cx, |_, window, _| window.activate_window()) {
            group.fail(error.to_string(), cx);
        }
    });
}

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum Kind {
    Normal,
    Popup,
    Floating,
    Dialog,
    LayerShell,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Titlebar {
    Standard,
    Hidden,
    Transparent,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum Background {
    Opaque,
    Transparent,
    Blurred,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum Decorations {
    Client,
    Server,
}

impl Decorations {
    pub(super) fn native(self) -> WindowDecorations {
        match self {
            Self::Client => WindowDecorations::Client,
            Self::Server => WindowDecorations::Server,
        }
    }
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Anchor {
    TopLeft,
    TopCenter,
    TopRight,
    LeftCenter,
    Center,
    RightCenter,
    BottomLeft,
    BottomCenter,
    BottomRight,
}

impl Anchor {
    fn origin(
        self,
        screen: Bounds<Pixels>,
        bounds: Bounds<Pixels>,
        [dx, dy]: [i32; 2],
    ) -> Point<Pixels> {
        let x = match self {
            Self::TopLeft | Self::LeftCenter | Self::BottomLeft => 0.,
            Self::TopCenter | Self::Center | Self::BottomCenter => 0.5,
            Self::TopRight | Self::RightCenter | Self::BottomRight => 1.,
        };
        let y = match self {
            Self::TopLeft | Self::TopCenter | Self::TopRight => 0.,
            Self::LeftCenter | Self::Center | Self::RightCenter => 0.5,
            Self::BottomLeft | Self::BottomCenter | Self::BottomRight => 1.,
        };
        point(
            screen.origin.x + (screen.size.width - bounds.size.width) * x + px(dx as f32),
            screen.origin.y + (screen.size.height - bounds.size.height) * y + px(dy as f32),
        )
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Features {
    kind: Kind,
    titlebar: Titlebar,
    background: Background,
    decorations: Option<Decorations>,
    position: Option<[i32; 2]>,
    anchor: Option<Anchor>,
    offset: Option<[i32; 2]>,
    display: Option<DisplayChoice>,
    min_size: Option<[NonZeroU16; 2]>,
    movable: bool,
    minimizable: bool,
    focus: bool,
    #[serde(default = "show_by_default")]
    show: bool,
    titlebar_drag: bool,
    tab_group: Option<String>,
    #[serde(default)]
    maximized: bool,
    #[serde(default)]
    display_p3: bool,
    traffic_lights: Option<[u16; 2]>,
    frame_rates: Option<FrameRates>,
    layer_shell: Option<Shell>,
    /// Encoded image bytes in hex.
    icon: Option<String>,
}

#[derive(Clone, Deserialize)]
#[serde(untagged)]
enum DisplayChoice {
    Index(u16),
    Uuid(String),
}

/// Frames per second; zero follows the display.
#[derive(Clone, Copy, Deserialize)]
#[serde(deny_unknown_fields)]
struct FrameRates {
    inactive: Option<u16>,
    low_power: Option<u16>,
    thermal: Option<u16>,
}

fn limit(interval: &mut Option<Duration>, rate: Option<u16>) {
    match rate {
        None => {}
        Some(0) => *interval = None,
        Some(rate) => *interval = Some(Duration::from_secs(1) / u32::from(rate)),
    }
}

fn show_by_default() -> bool {
    true
}

impl Background {
    pub(super) fn native(&self) -> WindowBackgroundAppearance {
        match self {
            Self::Opaque => WindowBackgroundAppearance::Opaque,
            Self::Transparent => WindowBackgroundAppearance::Transparent,
            Self::Blurred => WindowBackgroundAppearance::Blurred,
        }
    }
}

impl Features {
    pub(super) fn validate(&self, dimensions: Option<[u16; 2]>) -> Result<(), &'static str> {
        if !self.show && (!matches!(self.kind, Kind::Normal) || !self.focus) {
            return Err("show: false requires a focusable normal window");
        }
        if let Some(shell) = &self.layer_shell
            && !(matches!(self.kind, Kind::LayerShell) && shell.valid())
        {
            return Err("invalid layer_shell options");
        }
        if self.position.is_some() && self.anchor.is_some() {
            return Err("choose position or anchor");
        }
        if self.offset.is_some() && self.anchor.is_none() {
            return Err("offset needs an anchor");
        }
        if (self.anchor.is_some() || self.position.is_some())
            && dimensions.is_none_or(|dims| dims.contains(&0))
        {
            return Err("window position requires a positive size");
        }
        if self.position.or(self.offset).is_some_and(|pair| {
            pair.iter()
                .any(|axis| !(-16_777_216..=16_777_216).contains(axis))
        }) {
            return Err("window coordinates out of range");
        }
        Ok(())
    }

    pub(super) fn apply(&self, options: &mut WindowOptions, cx: &App) -> Result<(), String> {
        if !self.show && !TEMPORARY_HIDE {
            return Err("initially hidden windows require macOS".into());
        }
        options.show = self.show;
        options.kind = match self.kind {
            Kind::Normal => WindowKind::Normal,
            Kind::Popup => WindowKind::PopUp,
            Kind::Floating => WindowKind::Floating,
            Kind::Dialog => WindowKind::Dialog,
            Kind::LayerShell => layer_shell(self.layer_shell.as_ref(), cx)?,
        };
        // Only X11 reads the icon, so leave other systems without the work.
        if let Some(icon) = &self.icon
            && cfg!(target_os = "linux")
        {
            let bytes = super::image_provider::decode_hex(icon)?;
            options.icon = Some(super::image_provider::pixels(&bytes)?.into());
        }
        options.is_movable = self.movable;
        options.is_minimizable = self.minimizable;
        options.app_owns_titlebar_drag = self.titlebar_drag;
        options.focus = self.focus;
        options.tabbing_identifier = self.tab_group.clone();
        options.window_background = self.background.native();
        options.window_decorations = self.decorations.map(Decorations::native);
        options.use_display_p3 = self.display_p3;
        if let Some(rates) = self.frame_rates {
            limit(&mut options.inactive_frame_interval, rates.inactive);
            limit(&mut options.low_power_frame_interval, rates.low_power);
            limit(&mut options.thermal_frame_interval, rates.thermal);
        }
        options.window_min_size = self
            .min_size
            .map(|[w, h]| size(px(f32::from(w.get())), px(f32::from(h.get()))));
        match self.titlebar {
            Titlebar::Standard => {}
            Titlebar::Hidden => options.titlebar = None,
            Titlebar::Transparent => {
                if let Some(titlebar) = options.titlebar.as_mut() {
                    titlebar.appears_transparent = true;
                }
            }
        }

        if let (Some([x, y]), Some(titlebar)) = (self.traffic_lights, options.titlebar.as_mut()) {
            titlebar.traffic_light_position = Some(point(px(x.into()), px(y.into())));
        }
        if self.maximized {
            let bounds = options.window_bounds.map_or_else(
                || Bounds::centered(None, size(px(800.), px(600.)), cx),
                |bounds| bounds.get_bounds(),
            );
            options.window_bounds = Some(WindowBounds::Maximized(bounds));
        }

        let display = if let Some(choice) = &self.display {
            let mut displays = cx.displays().into_iter();
            let selected = match choice {
                DisplayChoice::Index(index) => displays.nth(usize::from(*index)),
                DisplayChoice::Uuid(wanted) => displays.find(|display| {
                    super::desktop::display_uuid(display.as_ref()).as_ref() == Some(wanted)
                }),
            }
            .ok_or_else(|| match choice {
                DisplayChoice::Index(index) => format!("display {index} is unavailable"),
                DisplayChoice::Uuid(wanted) => format!("display {wanted} is unavailable"),
            })?;
            options.display_id = Some(selected.id());
            Some(selected)
        } else {
            None
        };
        if let Some(bounds) = options.window_bounds.as_mut() {
            let (WindowBounds::Windowed(rect)
            | WindowBounds::Fullscreen(rect)
            | WindowBounds::Maximized(rect)) = bounds;
            if let Some([x, y]) = self.position {
                rect.origin = point(px(x as f32), px(y as f32));
            } else if self.anchor.is_some() || display.is_some() {
                let screen = display
                    .or_else(|| cx.primary_display())
                    .ok_or_else(|| "no display for window placement".to_string())?;
                rect.origin = self.anchor.unwrap_or(Anchor::Center).origin(
                    screen.bounds(),
                    *rect,
                    self.offset.unwrap_or([0, 0]),
                );
            }
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Deserialize, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Edge {
    Top,
    Right,
    Bottom,
    Left,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum ShellLayer {
    Background,
    Bottom,
    Top,
    Overlay,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Keyboard {
    None,
    Exclusive,
    OnDemand,
}

/// Placement of a layer shell window. The margin is top, right, bottom and left.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
#[cfg_attr(
    not(all(target_os = "linux", feature = "host-windows")),
    allow(dead_code)
)]
struct Shell {
    layer: Option<ShellLayer>,
    edges: Option<Vec<Edge>>,
    margin: Option<[i32; 4]>,
    reserve: Option<i32>,
    reserve_edge: Option<Edge>,
    keyboard: Option<Keyboard>,
    namespace: Option<String>,
}

impl Shell {
    fn valid(&self) -> bool {
        let named = |edge| self.edges.as_ref().is_some_and(|all| all.contains(&edge));
        self.reserve.is_none_or(|n| (-1..=65_535).contains(&n))
            && self.reserve_edge.is_none_or(named)
    }
}

#[cfg(all(target_os = "linux", feature = "host-windows"))]
fn layer_shell(wanted: Option<&Shell>, cx: &App) -> Result<WindowKind, String> {
    use gpui::layer_shell::{Anchor, KeyboardInteractivity, Layer, LayerShellOptions};

    if !cx.compositor_name().eq_ignore_ascii_case("wayland") {
        return Err("layer_shell requires a Wayland session".into());
    }
    let mut options = LayerShellOptions {
        namespace: "gpui-rb".into(),
        anchor: Anchor::LEFT | Anchor::RIGHT | Anchor::BOTTOM,
        margin: Some((px(0.), px(0.), px(40.), px(0.))),
        keyboard_interactivity: KeyboardInteractivity::None,
        ..Default::default()
    };
    let Some(shell) = wanted else {
        return Ok(WindowKind::LayerShell(options));
    };
    let anchor = |edge: &Edge| match edge {
        Edge::Top => Anchor::TOP,
        Edge::Right => Anchor::RIGHT,
        Edge::Bottom => Anchor::BOTTOM,
        Edge::Left => Anchor::LEFT,
    };
    if let Some(edges) = &shell.edges {
        options.anchor = edges.iter().map(anchor).collect();
        // The usual gap belongs to the usual place.
        options.margin = None;
    }
    if let Some(sides) = shell.margin {
        let [top, right, bottom, left] = sides.map(|n| px(n as f32));
        options.margin = Some((top, right, bottom, left));
    }
    if let Some(layer) = shell.layer {
        options.layer = match layer {
            ShellLayer::Background => Layer::Background,
            ShellLayer::Bottom => Layer::Bottom,
            ShellLayer::Top => Layer::Top,
            ShellLayer::Overlay => Layer::Overlay,
        };
    }
    if let Some(keyboard) = shell.keyboard {
        options.keyboard_interactivity = match keyboard {
            Keyboard::None => KeyboardInteractivity::None,
            Keyboard::Exclusive => KeyboardInteractivity::Exclusive,
            Keyboard::OnDemand => KeyboardInteractivity::OnDemand,
        };
    }
    options.exclusive_zone = shell.reserve.map(|n| px(n as f32));
    options.exclusive_edge = shell.reserve_edge.as_ref().map(anchor);
    if let Some(namespace) = &shell.namespace {
        options.namespace.clone_from(namespace);
    }
    Ok(WindowKind::LayerShell(options))
}

#[cfg(not(all(target_os = "linux", feature = "host-windows")))]
fn layer_shell(_: Option<&Shell>, _: &App) -> Result<WindowKind, String> {
    Err("layer_shell requires a Linux Wayland build".into())
}

#[derive(Deserialize, Clone, Copy)]
#[serde(rename_all = "lowercase")]
enum ContentType {
    Web,
    Text,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Embedded {
    id: NonZeroU64,
    content_type: ContentType,
    #[serde(deserialize_with = "plain_text")]
    content: String,
    width: NonZeroU16,
    height: NonZeroU16,
}

fn plain_text<'de, D: Deserializer<'de>>(deserializer: D) -> Result<String, D::Error> {
    let value = String::deserialize(deserializer)?;
    if value.len() > 65_536 || value.contains('\0') {
        return Err(D::Error::custom("invalid native view text"));
    }
    Ok(value)
}

impl Embedded {
    pub(super) fn element(&self, window: &mut Window, cx: &mut App) -> AnyElement {
        let frame = div()
            .w(px(f32::from(self.width.get())))
            .h(px(f32::from(self.height.get())))
            .flex_none()
            .overflow_hidden();
        #[cfg(all(target_os = "macos", feature = "host-windows"))]
        {
            let key = match self.content_type {
                ContentType::Web => "gpui-web",
                ContentType::Text => "gpui-text",
            };
            // Keep AppKit's native edits while the initial text in the same slot is unchanged.
            let state = window.use_keyed_state((key, self.id.get()), cx, |window, cx| {
                mac::Attachment::new(self, window, cx)
            });
            if state.read(cx).initial != self.content {
                state.update(cx, |state, cx| {
                    *state = mac::Attachment::new(self, window, cx)
                });
            }
            match &state.read(cx).view {
                Ok(view) => frame.child(view.clone()).into_any_element(),
                Err(error) => frame
                    .child(format!("Native view unavailable: {error}"))
                    .into_any_element(),
            }
        }
        #[cfg(not(all(target_os = "macos", feature = "host-windows")))]
        {
            let _ = (window, cx, self.id, self.content_type);
            frame.child(self.content.clone()).into_any_element()
        }
    }
}

#[cfg(all(target_os = "macos", feature = "host-windows"))]
mod mac {
    use super::{ContentType, Embedded};
    use gpui::{App, NativeView, Window};
    use objc2::{
        MainThreadMarker, class, msg_send,
        rc::{Allocated, Retained},
        runtime::AnyObject,
    };
    use objc2_foundation::{NSPoint, NSRect, NSSize};
    use std::{ffi::CString, ptr::NonNull};

    #[link(name = "WebKit", kind = "framework")]
    unsafe extern "C" {}

    pub(super) struct Attachment {
        pub(super) initial: String,
        pub(super) view: Result<NativeView, String>,
    }

    impl Attachment {
        pub(super) fn new(node: &Embedded, window: &mut Window, cx: &mut App) -> Self {
            Self {
                initial: node.content.clone(),
                view: attach(node, window, cx),
            }
        }
    }

    fn page(text: &str) -> String {
        let escaped = text
            .replace('&', "&amp;")
            .replace('<', "&lt;")
            .replace('>', "&gt;");
        format!(
            r#"<!doctype html><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; form-action 'none'; base-uri 'none'">
<style>body{{font:16px system-ui;margin:16px;white-space:pre-wrap}}input{{font:inherit;max-width:100%}}</style>
<div>{escaped}</div><input aria-label="Page input" placeholder="A field in the page">"#
        )
    }

    fn attach(node: &Embedded, window: &mut Window, cx: &mut App) -> Result<NativeView, String> {
        let _main = MainThreadMarker::new().ok_or("AppKit requires the main thread")?;
        let bytes = match node.content_type {
            ContentType::Web => CString::new(page(&node.content)),
            ContentType::Text => CString::new(node.content.as_str()),
        }
        .map_err(|err| err.to_string())?;
        // SAFETY: Class selectors and object layouts are from AppKit/WebKit.
        // The string is NUL-terminated UTF-8. GPUI retains the freshly allocated,
        // unattached NSView for its entire attachment before the local retain drops.
        unsafe {
            let text: Retained<AnyObject> =
                msg_send![class!(NSString), stringWithUTF8String: bytes.as_ptr()];
            let view = match node.content_type {
                ContentType::Web => {
                    let allocated: Allocated<AnyObject> = msg_send![class!(WKWebView), alloc];
                    let web: Retained<AnyObject> = msg_send![allocated, init];
                    let _: *mut AnyObject = msg_send![&*web, loadHTMLString: &*text, baseURL: std::ptr::null::<AnyObject>()];
                    web
                }
                ContentType::Text => {
                    let rect = NSRect::new(
                        NSPoint::new(0., 0.),
                        NSSize::new(f64::from(node.width.get()), f64::from(node.height.get())),
                    );
                    let allocated: Allocated<AnyObject> = msg_send![class!(NSTextView), alloc];
                    let editor: Retained<AnyObject> = msg_send![allocated, initWithFrame: rect];
                    let _: () = msg_send![&*editor, setString: &*text];
                    editor
                }
            };
            NativeView::new(NonNull::from(&*view).cast(), window, cx).map_err(|err| err.to_string())
        }
    }
}
