use super::weight::Weight;
use gpui::{
    App, Font, FontStyle, SharedString, TextRun, Window, font, font_name_with_fallbacks, px,
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::borrow::Cow;
use std::io::Read;
use std::num::NonZeroU16;
use std::path::{Path, PathBuf};

const LIMIT: u64 = 128 * 1024 * 1024;

/// Read and check a font file. Safe to run on a background thread.
fn read(path: &Path) -> Result<Vec<u8>, String> {
    // Opening a pipe would wait for a writer, so look at the path first.
    if !std::fs::metadata(path)
        .map_err(|e| e.to_string())?
        .is_file()
    {
        return Err("expected a regular font file".into());
    }
    let file = std::fs::File::open(path).map_err(|e| e.to_string())?;
    let mut bytes = Vec::new();
    file.take(LIMIT + 1)
        .read_to_end(&mut bytes)
        .map_err(|e| e.to_string())?;
    if bytes.len() as u64 > LIMIT {
        return Err("font file exceeds 128 MiB".into());
    }
    check(&bytes)?;
    Ok(bytes)
}

/// Read every file or none, and name the file that failed if there are several.
pub(super) fn read_all(paths: &[PathBuf]) -> Result<Vec<Vec<u8>>, String> {
    let name = |path: &Path| path.file_name().unwrap_or_default().display().to_string();
    paths
        .iter()
        .map(|path| {
            read(path).map_err(|reason| {
                if paths.len() == 1 {
                    reason
                } else {
                    format!("{}: {reason}", name(path))
                }
            })
        })
        .collect()
}

fn number(bytes: &[u8], at: usize, width: usize) -> Option<usize> {
    let field = bytes.get(at..at.checked_add(width)?)?;
    Some(field.iter().fold(0, |n, byte| n << 8 | usize::from(*byte)))
}

/// Some platforms accept any bytes and silently load nothing, so check that every
/// table of every face lies inside the file.
fn check(bytes: &[u8]) -> Result<(), String> {
    const FACES: usize = 256;

    let faces: Option<Vec<usize>> = if bytes.starts_with(b"ttcf") {
        number(bytes, 8, 4)
            .filter(|count| (1..=FACES).contains(count))
            .and_then(|count| (0..count).map(|i| number(bytes, 12 + i * 4, 4)).collect())
    } else {
        Some(vec![0])
    };
    for face in faces.ok_or("damaged font collection")? {
        let kind = bytes.get(face..).unwrap_or_default();
        if ![b"\0\x01\0\0", b"OTTO", b"true"]
            .iter()
            .any(|magic| kind.starts_with(*magic))
        {
            return Err("expected a TrueType or OpenType font".into());
        }
        let tables = number(bytes, face + 4, 2).filter(|count| *count > 0);
        let complete = tables.is_some_and(|count| {
            (0..count).all(|i| {
                let record = face + 12 + i * 16;
                let end = number(bytes, record + 8, 4)
                    .zip(number(bytes, record + 12, 4))
                    .and_then(|(offset, length)| offset.checked_add(length));
                end.is_some_and(|end| end <= bytes.len())
            })
        });
        if !complete {
            return Err("damaged or incomplete font file".into());
        }
    }
    Ok(())
}

/// Load checked fonts together and name the families they added. A draw between two files
/// of one family would make macOS keep only the first.
pub(super) fn add(files: Vec<Vec<u8>>, cx: &mut App) -> Result<Vec<String>, String> {
    let before = cx.text_system().all_font_names();
    cx.text_system()
        .add_fonts(files.into_iter().map(Cow::Owned).collect())
        .map_err(|e| e.to_string())?;
    // Text already on screen may have fallen back to another font.
    cx.refresh_windows();
    let mut added = cx.text_system().all_font_names();
    added.retain(|name| !before.contains(name));
    Ok(added)
}

/// The families GPUI 0.3.0 tries when it cannot find the one a style names.
const FALLBACKS: [&str; 10] = [
    "Lilex",
    "IBM Plex Sans",
    "Helvetica",
    "Segoe UI",
    "Ubuntu",
    "Adwaita Sans",
    "Cantarell",
    "Noto Sans",
    "DejaVu Sans",
    "Arial",
];

/// The family GPUI looks for under this name. Several names can share one font.
fn real_name(family: &str) -> &str {
    let system = if cfg!(target_os = "macos") {
        ".AppleSystemUIFont"
    } else {
        "IBM Plex Sans"
    };
    font_name_with_fallbacks(family, system)
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum Named {
    Oblique,
}

/// Upright or italic as a flag, or a named slant.
#[derive(Clone, Copy, Deserialize)]
#[serde(untagged)]
pub(super) enum Slant {
    Italic(bool),
    Named(Named),
}

impl From<Slant> for FontStyle {
    fn from(slant: Slant) -> Self {
        match slant {
            Slant::Italic(false) => Self::Normal,
            Slant::Italic(true) => Self::Italic,
            Slant::Named(Named::Oblique) => Self::Oblique,
        }
    }
}

/// Load families away from the window, because a font file can be large.
pub(super) fn warm(families: Vec<String>, weight: Weight, slant: Slant, cx: &App) {
    let system = cx.text_system().clone();
    let fonts: Vec<Font> = families
        .into_iter()
        .map(|family| styled(family.into(), weight, slant))
        .collect();
    cx.background_executor()
        .spawn(async move { system.prewarm_fonts(&fonts) })
        .detach();
}

fn styled(family: SharedString, weight: Weight, slant: Slant) -> Font {
    Font {
        weight: weight.font(),
        style: slant.into(),
        ..font(family)
    }
}

/// Metrics in logical pixels, or null when the family is not available.
pub(super) fn metrics(
    family: &str,
    size: NonZeroU16,
    weight: Weight,
    italic: Slant,
    cx: &App,
) -> Value {
    let system = cx.text_system();
    let wanted = styled(family.to_owned().into(), weight, italic);
    let id = system.resolve_font(&wanted);
    // An unknown family resolves to one of GPUI's fallbacks, which goes by another name.
    // Any other owner is a second name of the same font, as with NanumGothic.
    if system.get_font_for_id(id).is_none_or(|found| {
        let owner = real_name(&found.family);
        owner != real_name(family) && FALLBACKS.contains(&owner)
    }) {
        return Value::Null;
    }
    let size = px(size.get().into());
    let around = system.bounding_box(id, size);
    let glyph_box = [
        around.origin.x,
        around.origin.y,
        around.size.width,
        around.size.height,
    ]
    .map(f32::from);
    let width = |measured: gpui::Result<gpui::Pixels>| measured.ok().map(f32::from);
    json!({
        "family": family, "size": f32::from(size) as u16,
        "ascent": f32::from(system.ascent(id, size)).abs(),
        "descent": f32::from(system.descent(id, size)).abs(),
        "cap_height": f32::from(system.cap_height(id, size)),
        "x_height": f32::from(system.x_height(id, size)),
        "em_width": width(system.em_advance(id, size)),
        "digit_width": width(system.ch_advance(id, size)),
        "units_per_em": system.units_per_em(id),
        "glyph_box": glyph_box,
    })
}

pub(super) struct Line {
    pub text: String,
    pub size: NonZeroU16,
    pub family: Option<String>,
    pub weight: Weight,
    pub italic: Slant,
}

pub(super) fn measure(line: Line, window: &Window) -> Value {
    let base = window.text_style();
    let family = line
        .family
        .map_or_else(|| base.font_family.clone(), SharedString::from);
    let run = TextRun {
        font: styled(family, line.weight, line.italic),
        ..base.to_run(line.text.len())
    };
    let shaped =
        window
            .text_system()
            .shape_line(line.text.into(), px(line.size.get().into()), &[run], None);
    json!({
        "width": f32::from(shaped.width),
        "ascent": f32::from(shaped.ascent).abs(),
        "descent": f32::from(shaped.descent).abs(),
    })
}
