use super::{Appearance, Node, View, WindowGroup};
use gpui::{prelude::*, *};
use serde::{Deserialize, Deserializer};
use std::{path::PathBuf, rc::Rc, sync::Arc};

#[derive(Default, Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum Fit {
    #[default]
    Contain,
    Cover,
    Fill,
    None,
    ScaleDown,
}
impl From<Fit> for ObjectFit {
    fn from(fit: Fit) -> Self {
        match fit {
            Fit::Contain => Self::Contain,
            Fit::Cover => Self::Cover,
            Fit::Fill => Self::Fill,
            Fit::None => Self::None,
            Fit::ScaleDown => Self::ScaleDown,
        }
    }
}

#[derive(Deserialize)]
#[serde(untagged)]
enum Status {
    Label(String),
    Content(Box<Node>),
}

#[derive(IntoElement)]
struct Replacement {
    status: Rc<Status>,
    owner: WeakEntity<View>,
    route: u64,
    failure: WindowGroup,
}

impl RenderOnce for Replacement {
    fn render(self, window: &mut Window, cx: &mut App) -> impl IntoElement {
        match self.status.as_ref() {
            Status::Label(text) => div().child(text.clone()).into_any_element(),
            Status::Content(child) => match self.owner.upgrade() {
                Some(view) => view.update(cx, |_, cx| {
                    child.element(self.route, &self.failure, window, cx)
                }),
                None => div().into_any_element(),
            },
        }
    }
}

fn label<'de, D: Deserializer<'de>>(de: D) -> Result<Option<Rc<Status>>, D::Error> {
    let status = Status::deserialize(de)?;
    if let Status::Label(text) = &status {
        if text.len() > 512 || text.trim().is_empty() || text.contains('\0') {
            return Err(serde::de::Error::custom("invalid image status"));
        }
    }
    Ok(Some(Rc::new(status)))
}

pub(super) fn encoded(hex: &str) -> Result<Arc<Image>, &'static str> {
    if !(2..=8_388_608).contains(&hex.len()) || hex.len() % 2 != 0 || !hex.is_ascii() {
        return Err("invalid encoded image length");
    }
    let data = super::image_provider::decode_hex(hex)?;
    let format = if data.starts_with(b"\x89PNG\r\n\x1a\n") {
        ImageFormat::Png
    } else if data.starts_with(b"\xff\xd8\xff") {
        ImageFormat::Jpeg
    } else if data.starts_with(b"BM") {
        ImageFormat::Bmp
    } else if data.starts_with(b"RIFF") && data.get(8..12) == Some(b"WEBP") {
        ImageFormat::Webp
    } else if data.len() >= 14
        && (data.starts_with(b"GIF87a") || data.starts_with(b"GIF89a"))
        && data[6..8] != [0, 0]
        && data[8..10] != [0, 0]
        && data.ends_with(b";")
    {
        ImageFormat::Gif
    } else if data.starts_with(b"II*\0") || data.starts_with(b"MM\0*") {
        ImageFormat::Tiff
    } else if data.starts_with(b"\0\0\x01\0") {
        ImageFormat::Ico
    } else if matches!(
        data.as_slice(),
        [b'P', b'1'..=b'7', b' ' | b'\t'..=b'\r', ..]
    ) {
        ImageFormat::Pnm
    } else {
        return Err("unsupported encoded image");
    };
    Ok(Arc::new(Image::from_bytes(format, data)))
}

fn cache_name<'de, D: Deserializer<'de>>(de: D) -> Result<Option<String>, D::Error> {
    super::image_cache::cache_key(de).map(Some)
}

#[derive(Deserialize)]
struct Wire {
    path: Option<PathBuf>,
    bytes: Option<String>,
    asset_key: Option<String>,
    #[serde(default)]
    failed: bool,
    style: Appearance,
    id: Option<usize>,
    #[serde(default)]
    fit: Fit,
    #[serde(default)]
    grayscale: bool,
    #[serde(default, deserialize_with = "label")]
    loading: Option<Rc<Status>>,
    #[serde(default, deserialize_with = "label")]
    fallback: Option<Rc<Status>>,
    #[serde(default, deserialize_with = "cache_name")]
    cache: Option<String>,
    provider: Option<super::image_store::Store>,
}

enum Source {
    Failed,
    File(PathBuf),
    Bytes(Arc<Image>),
    Stored(Arc<Image>, Resource, super::image_store::Store),
}

#[derive(Deserialize)]
#[serde(try_from = "Wire")]
pub(super) struct Picture {
    source: Source,
    style: Appearance,
    fit: Fit,
    grayscale: bool,
    loading: Option<Rc<Status>>,
    fallback: Option<Rc<Status>>,
    id: Option<usize>,
    cache: Option<String>,
    provider: Option<super::image_store::Store>,
}

impl TryFrom<Wire> for Picture {
    type Error = &'static str;
    fn try_from(mut wire: Wire) -> Result<Self, Self::Error> {
        if wire.provider.is_some() && wire.cache.is_some() {
            return Err("image cannot have a provider and a second cache");
        }
        let source = match (wire.path, wire.bytes, wire.failed, wire.asset_key) {
            (None, None, true, None) if wire.fallback.is_some() && wire.cache.is_none() => {
                Source::Failed
            }
            (Some(path), None, false, None) => Source::File(path),
            (None, Some(hex), false, key) if wire.cache.is_none() && wire.id.is_some() => {
                match (wire.provider.take(), key) {
                    (None, None) => Source::Bytes(encoded(&hex)?),
                    (Some(store), Some(key)) => {
                        Source::Stored(encoded(&hex)?, super::image_store::embedded(key)?, store)
                    }
                    _ => return Err("encoded provider images require a matching asset key"),
                }
            }
            _ => return Err("expected exactly one local or encoded image"),
        };
        Ok(Self {
            source,
            style: wire.style,
            fit: wire.fit,
            grayscale: wire.grayscale,
            loading: wire.loading,
            fallback: wire.fallback,
            id: wire.id,
            cache: wire.cache,
            provider: wire.provider,
        })
    }
}

impl Picture {
    pub(super) fn passive_tooltip(&self, mut check: impl FnMut(&Node) -> bool) -> bool {
        [self.loading.as_deref(), self.fallback.as_deref()]
            .into_iter()
            .flatten()
            .all(|status| match status {
                Status::Label(_) => true,
                Status::Content(node) => check(node),
            })
    }

    pub fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let image = match &self.source {
            Source::Failed => img(ImageSource::Custom(Arc::new(|_, _| {
                Some(Err(image_error("image source unavailable")))
            }))),
            Source::File(path) => img(path.clone()),
            Source::Bytes(bytes) => img(bytes.clone()),
            Source::Stored(bytes, key, store) => {
                // GPUI's ImageSource::Image bypasses ImageCache. Bind the provider
                // here but load only when Img actually requests this source.
                let provider = store.bind(window, cx);
                let (bytes, key) = (bytes.clone(), key.clone());
                img(ImageSource::Custom(Arc::new(move |window, cx| {
                    let result = provider.update(cx, |provider, cx| {
                        provider.load_bytes(&key, &bytes, window, cx)
                    });
                    Some(result.map_err(image_error))
                })))
            }
        };
        let replacement = |status: Rc<Status>| {
            let owner = cx.weak_entity();
            let failure = failure.clone();
            move || {
                Replacement {
                    status: status.clone(),
                    owner: owner.clone(),
                    route,
                    failure: failure.clone(),
                }
                .into_any_element()
            }
        };
        let image = image
            .object_fit(self.fit.into())
            .grayscale(self.grayscale)
            .when_some(self.loading.clone(), |i, label| {
                i.with_loading(replacement(label))
            })
            .when_some(self.fallback.clone(), |i, label| {
                i.with_fallback(replacement(label))
            })
            .when_some(self.provider.as_ref(), |i, store| {
                i.image_cache(&store.bind(window, cx))
            })
            .when(self.style.width.is_some(), |i| i.w_full())
            .when(self.style.height.is_some(), |i| i.h_full());
        self.style
            .apply(div())
            .overflow_hidden()
            .child(Cached {
                image,
                id: self.id,
                key: self.cache.clone(),
            })
            .into_any_element()
    }
}

fn image_error(message: impl Into<String>) -> ImageCacheError {
    ImageCacheError::Io(Arc::new(std::io::Error::new(
        std::io::ErrorKind::InvalidData,
        message.into(),
    )))
}

#[derive(IntoElement)]
struct Cached {
    image: Img,
    id: Option<usize>,
    key: Option<String>,
}

impl RenderOnce for Cached {
    fn render(self, window: &mut Window, cx: &mut App) -> impl IntoElement {
        let image = self.image.when_some(self.key, |image, key| {
            let id: SharedString = format!("gpui-rb:img:{key}").into();
            image.image_cache(&super::image_cache::retained(id, window, cx))
        });
        match self.id {
            Some(id) => image.id(("gif", id)).into_any_element(),
            None => image.into_any_element(),
        }
    }
}

pub(super) fn extensions() -> Vec<String> {
    Img::extensions().iter().map(|s| s.to_string()).collect()
}
