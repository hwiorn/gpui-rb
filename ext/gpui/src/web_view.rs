// Other systems only check what they would show.
#![cfg_attr(
    not(all(target_os = "macos", feature = "host-windows")),
    allow(dead_code)
)]

use super::{View, WindowGroup};
use gpui::{App, Context, Window, prelude::*};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::num::{NonZeroU16, NonZeroU64};

#[derive(Deserialize, Clone)]
#[serde(deny_unknown_fields)]
pub(super) struct Config {
    /// Ask Ruby before the main frame follows an address.
    policy: bool,
    messages: bool,
    /// The UUID of a persistent data store. Without one, data stays in memory.
    profile: Option<String>,
}

#[derive(Deserialize)]
#[serde(try_from = "Request")]
pub(super) struct Source {
    revision: u64,
    content: Content,
}

enum Content {
    Url(String),
    Html {
        html: String,
        base_url: Option<String>,
    },
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Request {
    revision: NonZeroU64,
    url: Option<String>,
    html: Option<String>,
    base_url: Option<String>,
}

impl TryFrom<Request> for Source {
    type Error = &'static str;

    fn try_from(request: Request) -> Result<Self, Self::Error> {
        if ![&request.url, &request.base_url]
            .into_iter()
            .flatten()
            .all(|url| loadable(url))
        {
            return Err("expected an http or https address");
        }
        let content = match (request.url, request.html, request.base_url) {
            (Some(url), None, None) => Content::Url(url),
            (None, Some(html), base_url) => Content::Html { html, base_url },
            _ => return Err("expected one web page source"),
        };
        Ok(Self {
            revision: request.revision.get(),
            content,
        })
    }
}

#[derive(Deserialize)]
pub(super) struct Shown {
    id: NonZeroU64,
    config: Config,
    source: Option<Source>,
    width: Option<NonZeroU16>,
    height: Option<NonZeroU16>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Cookie {
    name: String,
    value: String,
    domain: String,
    path: String,
    /// Seconds since 1970, or nothing for a cookie that ends with the session.
    expires: Option<f64>,
    secure: bool,
    http_only: bool,
    same_site: Option<SameSite>,
}

#[derive(Deserialize, Serialize, Clone, Copy)]
#[serde(rename_all = "lowercase")]
enum SameSite {
    Lax,
    Strict,
}

#[derive(Deserialize, Clone, Copy)]
#[serde(rename_all = "lowercase")]
pub(super) enum Action {
    Back,
    Forward,
    Reload,
    Stop,
    Close,
}

pub(super) enum Ask {
    Cookies,
    SetCookie(Cookie),
    DeleteCookie(Cookie),
    ClearData,
    Script(String),
}

impl Ask {
    /// Ruby expects [value, error] where there is a value and only the error elsewhere.
    fn refused(&self, reason: &str) -> Value {
        match self {
            Self::Cookies | Self::Script(_) => json!([null, reason]),
            _ => json!(reason),
        }
    }
}

fn scheme(url: &str) -> Option<String> {
    url.split_once(':')
        .map(|(scheme, _)| scheme.to_ascii_lowercase())
}

fn loadable(url: &str) -> bool {
    matches!(scheme(url).as_deref(), Some("http" | "https"))
}

#[cfg(all(target_os = "macos", feature = "host-windows"))]
pub(super) use mac::{act, ask, forget, load, start};

#[cfg(all(target_os = "macos", feature = "host-windows"))]
mod depth;
#[cfg(all(target_os = "macos", feature = "host-windows"))]
mod mac;

#[cfg(not(all(target_os = "macos", feature = "host-windows")))]
mod absent {
    use super::*;

    pub fn start(_: WindowGroup, _: &mut App) {}
    pub fn forget(_: u64, _: &mut App) {}
    pub fn load(_: u64, _: &Config, _: &Source, _: &mut Window, _: &mut App) {}
    pub fn act(_: u64, _: u64, _: Action, _: &mut App) {}

    pub fn ask(ticket: u64, _: u64, _: &Config, ask: Ask, _: &mut Window, cx: &mut Context<View>) {
        let weak = cx.weak_entity();
        cx.defer(move |cx| {
            if let Some(view) = weak.upgrade() {
                let value = ask.refused("web views need macOS");
                view.update(cx, |view, cx| view.finish_reply(ticket, Ok(value), cx));
            }
        });
    }
}
#[cfg(not(all(target_os = "macos", feature = "host-windows")))]
pub(super) use absent::{act, ask, forget, load, start};

impl Shown {
    pub(super) fn element(&self, window: &mut Window, cx: &mut App) -> gpui::AnyElement {
        let frame = gpui::div().min_w_0().min_h_0().overflow_hidden();
        let frame = match self.width {
            Some(width) => frame.w(gpui::px(f32::from(width.get()))).flex_shrink_0(),
            None => frame.w_full(),
        };
        let frame = match self.height {
            Some(height) => frame.h(gpui::px(f32::from(height.get()))).flex_shrink_0(),
            None => frame.h_full(),
        };
        #[cfg(all(target_os = "macos", feature = "host-windows"))]
        match mac::show(self, window, cx) {
            Ok(view) => frame.child(view).into_any_element(),
            Err(error) => frame
                .child(format!("Web view unavailable: {error}"))
                .into_any_element(),
        }
        #[cfg(not(all(target_os = "macos", feature = "host-windows")))]
        {
            let _ = (window, cx, self.id, &self.config);
            frame.child("Web views need macOS").into_any_element()
        }
    }
}
