use super::Appearance;
use gpui::{prelude::*, *};
use serde::Deserialize;

#[derive(Deserialize)]
#[serde(untagged, deny_unknown_fields)]
enum ColorWire {
    Rgb(u32),
    Rgba { rgba: u32 },
}

#[derive(Clone, Copy, Deserialize)]
#[serde(try_from = "ColorWire")]
pub(super) struct Color(pub(super) Rgba);

impl TryFrom<ColorWire> for Color {
    type Error = &'static str;

    fn try_from(value: ColorWire) -> Result<Self, Self::Error> {
        match value {
            ColorWire::Rgb(n) if n <= 0xffffff => Ok(Self(rgb(n))),
            ColorWire::Rgb(_) => Err("expected a 24-bit RGB color"),
            ColorWire::Rgba { rgba: n } => Ok(Self(rgba(n))),
        }
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Space {
    Srgb,
    Oklab,
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
enum Paint {
    Gradient {
        from: Color,
        to: Color,
        angle: f64,
        start: f64,
        stop: f64,
        space: Space,
    },
    Pattern {
        color: Color,
        stripe: f64,
        gap: f64,
    },
    Checkerboard {
        color: Color,
        size: f64,
    },
}

#[derive(Deserialize)]
#[serde(untagged)]
enum FillWire {
    Solid(Color),
    Paint(Paint),
}

#[derive(Deserialize, Clone, Copy)]
#[serde(try_from = "FillWire")]
pub(super) struct Fill(Background);

impl Fill {
    pub(super) fn background(self) -> Background {
        self.0
    }
}

impl TryFrom<FillWire> for Fill {
    type Error = &'static str;

    fn try_from(wire: FillWire) -> Result<Self, Self::Error> {
        let background = match wire {
            FillWire::Solid(color) => color.0.into(),
            FillWire::Paint(Paint::Gradient {
                from,
                to,
                angle,
                start,
                stop,
                space,
            }) => {
                if !(0.0..=360.0).contains(&angle)
                    || !(0.0..=1.0).contains(&start)
                    || !(start..=1.0).contains(&stop)
                {
                    return Err("invalid background gradient");
                }
                linear_gradient(
                    angle as f32,
                    linear_color_stop(from.0, start as f32),
                    linear_color_stop(to.0, stop as f32),
                )
                .color_space(match space {
                    Space::Srgb => ColorSpace::Srgb,
                    Space::Oklab => ColorSpace::Oklab,
                })
            }
            FillWire::Paint(Paint::Pattern { color, stripe, gap }) => {
                // pattern_slash multiplies each distance by 255 and packs both into a u32.
                if !(0.01..=255.0).contains(&stripe) || !(0.01..=255.0).contains(&gap) {
                    return Err("invalid slash pattern");
                }
                pattern_slash(color.0, stripe as f32, gap as f32)
            }
            FillWire::Paint(Paint::Checkerboard { color, size }) => {
                if !(0.01..=65535.0).contains(&size) {
                    return Err("invalid checkerboard size");
                }
                checkerboard(color.0, size as f32)
            }
        };
        Ok(Self(background))
    }
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
enum ShadowWire {
    Shadow {
        color: Color,
        dx: f64,
        dy: f64,
        blur: f64,
        spread: f64,
        inset: bool,
    },
}

#[derive(Deserialize)]
#[serde(try_from = "Vec<ShadowWire>")]
pub(super) struct Shadows(pub(super) Vec<BoxShadow>);

impl TryFrom<Vec<ShadowWire>> for Shadows {
    type Error = &'static str;

    fn try_from(wire: Vec<ShadowWire>) -> Result<Self, Self::Error> {
        if wire.len() > 16 {
            return Err("too many box shadows");
        }
        let mut shadows = Vec::with_capacity(wire.len());
        for ShadowWire::Shadow {
            color,
            dx,
            dy,
            blur,
            spread,
            inset,
        } in wire
        {
            if ![dx, dy, spread]
                .iter()
                .all(|n| (-65535.0..=65535.0).contains(n))
                || !(0.0..=65535.0).contains(&blur)
            {
                return Err("invalid box shadow");
            }
            let shadow = BoxShadow::new(px(dx as f32), px(dy as f32), color.0.into())
                .blur_radius(px(blur as f32))
                .spread_radius(px(spread as f32));
            shadows.push(if inset { shadow.inset() } else { shadow });
        }
        Ok(Self(shadows))
    }
}

#[derive(Deserialize)]
#[serde(untagged, deny_unknown_fields)]
enum HoverWire {
    Color(Color),
    Style { style: Box<Appearance> },
}

#[derive(Deserialize)]
#[serde(try_from = "HoverWire")]
pub(super) struct Hover(HoverWire);

impl TryFrom<HoverWire> for Hover {
    type Error = &'static str;

    fn try_from(wire: HoverWire) -> Result<Self, Self::Error> {
        if let HoverWire::Style { style } = &wire
            && style.hover.is_some()
        {
            return Err("hover styles cannot contain hover");
        }
        Ok(Self(wire))
    }
}

impl Hover {
    pub(super) fn apply(&self, base: StyleRefinement) -> StyleRefinement {
        match &self.0 {
            HoverWire::Color(color) => base.bg(color.0),
            // GPUI supplies an empty refinement. Reuse the normal appearance mapping
            // so hover and group-hover retain typography, geometry and brush semantics.
            HoverWire::Style { style } => style.apply_layout(div()).style().clone(),
        }
    }
}
