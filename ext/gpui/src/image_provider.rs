use super::*;
use ::image::{AnimationDecoder, Frame, ImageDecoder, ImageResult, Limits};
use serde::{Serialize, Serializer};
use std::{io::Cursor, sync::Arc};

pub(super) fn decode_hex(hex: &str) -> Result<Vec<u8>, &'static str> {
    if hex.is_empty() || hex.len() % 2 != 0 || !hex.is_ascii() {
        return Err("invalid cached image length");
    }
    (0..hex.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&hex[i..i + 2], 16).map_err(|_| "invalid cached image hex"))
        .collect()
}

pub(super) fn decode(bytes: &[u8]) -> Result<Arc<RenderImage>, String> {
    render(decode_frames(bytes, usize::MAX))
}

/// The first frame as RGBA pixels.
pub(super) fn pixels(bytes: &[u8]) -> Result<::image::RgbaImage, String> {
    let frame = decode_frames(bytes, 1)
        .map_err(|error| error.to_string())?
        .pop()
        .ok_or("image contains no frames")?;
    Ok(frame.into_buffer())
}

/// The first frame as a PNG file, for formats other programs rarely read.
pub(super) fn to_png(bytes: &[u8]) -> Result<Vec<u8>, String> {
    let mut png = Cursor::new(Vec::new());
    pixels(bytes)?
        .write_to(&mut png, ::image::ImageFormat::Png)
        .map_err(|error| error.to_string())?;
    Ok(png.into_inner())
}

/// Only the first frame, for pictures that do not move.
pub(super) fn decode_first(bytes: &[u8]) -> Result<Arc<RenderImage>, String> {
    // GPUs commonly refuse larger textures.
    const SIDE: i32 = 16_384;

    let image = render(decode_frames(bytes, 1))?;
    let size = image.size(0);
    if size.width.0 > SIDE || size.height.0 > SIDE {
        return Err(format!("image sides exceed {SIDE} pixels"));
    }
    Ok(image)
}

fn render(frames: ImageResult<Vec<Frame>>) -> Result<Arc<RenderImage>, String> {
    let mut frames = frames.map_err(|error| error.to_string())?;
    if frames.is_empty() {
        return Err("image contains no frames".into());
    }
    for frame in &mut frames {
        for pixel in frame.buffer_mut().pixels_mut() {
            pixel.0.swap(0, 2);
        }
    }
    Ok(Arc::new(RenderImage::new(frames)))
}

fn decode_frames(bytes: &[u8], count: usize) -> ImageResult<Vec<Frame>> {
    let mut limits = Limits::default();
    limits.max_alloc = Some(64 * 1024 * 1024);
    let format = ::image::guess_format(bytes)?;
    if format == ::image::ImageFormat::Gif {
        let decoder = ::image::codecs::gif::GifDecoder::new(Cursor::new(bytes))?;
        return animated_frames(decoder, limits, count);
    }
    if format == ::image::ImageFormat::WebP {
        let mut decoder = ::image::codecs::webp::WebPDecoder::new(Cursor::new(bytes))?;
        if decoder.has_animation() {
            decoder.set_background_color(::image::Rgba([0, 0, 0, 0]))?;
            return animated_frames(decoder, limits, count);
        }
    }
    let mut reader = ::image::ImageReader::with_format(Cursor::new(bytes), format);
    reader.limits(limits.clone());
    let mut decoder = reader.into_decoder()?;
    let (w, h) = decoder.dimensions();
    limits
        .clone()
        .reserve_buffer(w, h, ::image::ColorType::Rgba8)?;
    limits.reserve(decoder.total_bytes())?;
    decoder.set_limits(limits)?;
    let orientation = decoder.orientation()?;
    let mut picture = ::image::DynamicImage::from_decoder(decoder)?;
    picture.apply_orientation(orientation);
    Ok(vec![Frame::new(picture.into_rgba8())])
}

// GPUI needs every frame and its original delay. Bound the whole decoded
// animation, not just the first frame copied into the Ruby snapshot.
fn animated_frames<'a>(
    mut decoder: impl AnimationDecoder<'a> + ImageDecoder,
    mut limits: Limits,
    count: usize,
) -> ImageResult<Vec<Frame>> {
    let (w, h) = decoder.dimensions();
    limits
        .clone()
        .reserve_buffer(w, h, ::image::ColorType::Rgba8)?;
    decoder.set_limits(limits.clone())?;
    decoder
        .into_frames()
        .take(count)
        .map(|result| {
            let frame = result?;
            limits.reserve_usize(frame.buffer().as_raw().len())?;
            Ok(frame)
        })
        .collect()
}

#[derive(Serialize)]
struct Pixels {
    width: i32,
    height: i32,
    bgra: String,
}

// Called only on a changed observation. Keep the source Arc in Rust until
// serialization, then pass a deep copy rather than a pointer or a GPU id.
pub(super) fn serialize_pixels<S: Serializer>(
    image: &Option<Arc<RenderImage>>,
    serializer: S,
) -> Result<S::Ok, S::Error> {
    let Some(image) = image else {
        return serializer.serialize_none();
    };
    let size = image.size(0);
    let bytes = image
        .as_bytes(0)
        .ok_or_else(|| serde::ser::Error::custom("missing decoded image frame"))?;
    let mut bgra = String::with_capacity(bytes.len() * 2);
    const HEX: &[u8] = b"0123456789abcdef";
    for &byte in bytes {
        bgra.push(HEX[(byte >> 4) as usize] as char);
        bgra.push(HEX[(byte & 15) as usize] as char);
    }
    Pixels {
        width: size.width.0,
        height: size.height.0,
        bgra,
    }
    .serialize(serializer)
}

#[derive(Deserialize)]
struct WireImage {
    width: u32,
    height: u32,
    bgra: String,
    style: Appearance,
}

#[derive(Deserialize)]
#[serde(try_from = "WireImage")]
pub(super) struct CachedImage {
    frame: Arc<RenderImage>,
    style: Appearance,
}

impl TryFrom<WireImage> for CachedImage {
    type Error = &'static str;

    fn try_from(wire: WireImage) -> Result<Self, Self::Error> {
        if wire.width == 0
            || wire.height == 0
            || (wire.width as usize)
                .checked_mul(wire.height as usize)
                .and_then(|n| n.checked_mul(8))
                != Some(wire.bgra.len())
        {
            return Err("invalid cached image dimensions");
        }
        let frame = ::image::RgbaImage::from_raw(wire.width, wire.height, decode_hex(&wire.bgra)?)
            .ok_or("invalid cached image buffer")?;
        Ok(Self {
            frame: Arc::new(RenderImage::new(vec![::image::Frame::new(frame)])),
            style: wire.style,
        })
    }
}

impl CachedImage {
    pub(super) fn element(&self) -> AnyElement {
        self.style
            .apply(div())
            .overflow_hidden()
            .child(
                img(self.frame.clone())
                    .when(self.style.width.is_some(), |i| i.w_full())
                    .when(self.style.height.is_some(), |i| i.h_full()),
            )
            .into_any_element()
    }
}
