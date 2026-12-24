use super::{Appearance, WindowGroup};
use gpui::{prelude::*, *};
use serde::Deserialize;

#[derive(Deserialize)]
pub struct Video {
    bmp: Option<String>,
    style: Appearance,
}

pub(super) fn frame(hex: &str, cx: &App) -> Result<std::sync::Arc<RenderImage>, String> {
    if hex.len() != (54 + 320 * 180 * 3) * 2 || !hex.is_ascii() {
        return Err("invalid video frame size".into());
    }
    let mut bytes = Vec::with_capacity(hex.len() / 2);
    for i in (0..hex.len()).step_by(2) {
        bytes.push(u8::from_str_radix(&hex[i..i + 2], 16).map_err(|_| "invalid video frame")?);
    }
    if &bytes[..2] != b"BM"
        || bytes[10..14] != 54u32.to_le_bytes()
        || bytes[14..18] != 40u32.to_le_bytes()
        || bytes[18..22] != 320u32.to_le_bytes()
        || bytes[22..26] != 180u32.to_le_bytes()
        || bytes[26..34] != [1, 0, 24, 0, 0, 0, 0, 0]
    {
        return Err("expected uncompressed 320x180 BGR24 BMP".into());
    }
    Image::from_bytes(ImageFormat::Bmp, bytes)
        .to_image_data(cx.svg_renderer())
        .map_err(|e| e.to_string())
}

impl Video {
    pub fn element(&self, window: &mut Window, cx: &mut App, failure: &WindowGroup) -> AnyElement {
        let mut container = self.style.apply(div()).overflow_hidden();
        if let Some(bmp) = &self.bmp {
            match frame(bmp, cx) {
                Ok(image) => {
                    container = container.child(img(image.clone()).w_full().h_full());
                    let group = failure.clone();
                    window.on_next_frame(move |window, cx| {
                        if let Err(error) = window.drop_image(image) {
                            group.fail(error.to_string(), cx);
                        }
                    });
                }
                Err(message) => failure.fail(message, cx),
            }
        }
        container.into_any_element()
    }
}
