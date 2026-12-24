use super::image_provider;
use ::image::{Frame, RgbaImage};
use gpui::RenderImage;
use std::{cell::RefCell, sync::Arc};

/// Bytes kept for images that recent paints did not load.
const BUDGET: usize = 64 * 1024 * 1024;
/// Images used this many draws ago can still be on the screen of some window.
const RECENT: u64 = 4;
/// Faded copies kept for images that updates load, such as the steps of a fade.
const COPIES: usize = 4;

struct Faded {
    opacity: f32,
    image: Arc<RenderImage>,
    used: u64,
    painted: bool,
}

struct Source {
    hex: String,
    /// Nothing when the bytes cannot be read, so that they are reported once.
    opaque: Option<Arc<RenderImage>>,
    faded: Vec<Faded>,
    /// The last draw that loaded this image while painting. Only those are sure to end:
    /// a hidden window still receives updates but no longer draws.
    painted: Option<u64>,
}

fn bytes(image: &RenderImage) -> usize {
    image.as_bytes(0).map_or(0, <[u8]>::len)
}

impl Source {
    fn size(&self) -> usize {
        let faded = self.faded.iter().map(|copy| &copy.image);
        self.hex.len()
            + self
                .opaque
                .iter()
                .chain(faded)
                .map(|i| bytes(i))
                .sum::<usize>()
    }
}

/// Measured canvases send their drawing on every paint, and a newly decoded image
/// would be uploaded to the GPU each time.
#[derive(Default)]
struct Store {
    draw: u64,
    painting: bool,
    /// Least recently used first.
    sources: Vec<Source>,
}

thread_local! {
    static STORE: RefCell<Store> = RefCell::default();
}

/// Call when a window starts to draw.
pub(super) fn begin_draw() {
    STORE.with_borrow_mut(|store| {
        store.draw += 1;
        store.trim();
    });
}

/// Run `load` for content Ruby sends during a draw, such as measured canvases, list rows
/// and container queries. It arrives again for the next draw, so its images are kept.
/// Drawings that arrive in an update hold their images themselves.
pub(super) fn painting<R>(load: impl FnOnce() -> R) -> R {
    STORE.with_borrow_mut(|store| store.painting = true);
    let result = load();
    STORE.with_borrow_mut(|store| store.painting = false);
    result
}

/// The first frame with its alpha scaled by `opacity`, or nothing for unreadable bytes.
pub(super) fn load(hex: &str, opacity: f32) -> Option<Arc<RenderImage>> {
    STORE.with_borrow_mut(|store| store.load(hex, opacity))
}

impl Store {
    fn load(&mut self, hex: &str, opacity: f32) -> Option<Arc<RenderImage>> {
        let (draw, painting) = (self.draw, self.painting);
        let mut source = match self.sources.iter().position(|source| source.hex == hex) {
            Some(index) => self.sources.remove(index),
            None => Source {
                hex: hex.to_owned(),
                opaque: image_provider::decode_hex(hex)
                    .map_err(str::to_owned)
                    .and_then(|bytes| image_provider::decode_first(&bytes))
                    .inspect_err(|error| eprintln!("GPUI canvas image: {error}"))
                    .ok(),
                faded: Vec::new(),
                painted: None,
            },
        };
        if painting {
            source.painted = Some(draw);
        }
        source.faded.retain(|copy| draw - copy.used <= RECENT);
        let image = source.opaque.clone().and_then(|opaque| {
            if opacity >= 1. {
                return Some(opaque);
            }
            if let Some(copy) = source.faded.iter_mut().find(|copy| copy.opacity == opacity) {
                copy.used = draw;
                copy.painted |= painting;
                return Some(copy.image.clone());
            }
            let image = fade(&opaque, opacity)?;
            // Without a draw no copy grows old, so count them too.
            let unpainted = source.faded.iter().filter(|copy| !copy.painted).count();
            if unpainted >= COPIES
                && let Some(oldest) = source.faded.iter().position(|copy| !copy.painted)
            {
                source.faded.remove(oldest);
            }
            source.faded.push(Faded {
                opacity,
                image: image.clone(),
                used: draw,
                painted: painting,
            });
            Some(image)
        });
        self.sources.push(source);
        self.trim();
        image
    }

    fn trim(&mut self) {
        let draw = self.draw;
        let visible = |source: &Source| source.painted.is_some_and(|at| draw - at <= RECENT);
        let others = self.sources.iter().filter(|source| !visible(source));
        let mut total: usize = others.map(Source::size).sum();
        self.sources.retain(|source| {
            let keep = total <= BUDGET || visible(source);
            if !keep {
                total -= source.size();
            }
            keep
        });
    }
}

/// GPUI keeps element opacity to itself, so fade the pixels.
fn fade(image: &RenderImage, opacity: f32) -> Option<Arc<RenderImage>> {
    let size = image.size(0);
    let mut pixels = image.as_bytes(0)?.to_vec();
    for pixel in pixels.chunks_exact_mut(4) {
        pixel[3] = (f32::from(pixel[3]) * opacity).round() as u8;
    }
    let buffer = RgbaImage::from_raw(size.width.0 as u32, size.height.0 as u32, pixels)?;
    Some(Arc::new(RenderImage::new(vec![Frame::new(buffer)])))
}
