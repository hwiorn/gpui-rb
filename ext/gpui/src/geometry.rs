use gpui::{DefiniteLength, Div, Length, prelude::*, px, relative};
use serde::{Deserialize, Deserializer, de::Error as _};
use std::num::NonZeroU16;

#[derive(Deserialize)]
#[serde(untagged)]
enum WireLength {
    Pixels(u16),
    Named(String),
}

#[derive(Clone, Copy, Deserialize)]
#[serde(try_from = "WireLength")]
pub(super) enum Dimension {
    Pixels(u16),
    Percent(f64),
    Auto,
}

impl TryFrom<WireLength> for Dimension {
    type Error = &'static str;

    fn try_from(raw: WireLength) -> Result<Self, Self::Error> {
        let text = match raw {
            WireLength::Pixels(px) => return Ok(Self::Pixels(px)),
            WireLength::Named(s) if s == "auto" => return Ok(Self::Auto),
            WireLength::Named(s) => s,
        };
        // Keep this grammar in sync with Style#checked_length. Parsing as a
        // float alone would also accept exponents, signs and non-finite values.
        let invalid = "expected 0%..100% with up to six decimal places";
        let value = text.strip_suffix('%').ok_or(invalid)?;
        let (whole, fraction) = value.split_once('.').unwrap_or((value, ""));
        if !(1..=3).contains(&whole.len())
            || (whole.len() > 1 && whole.starts_with('0'))
            || (fraction.is_empty() && whole != value)
            || fraction.len() > 6
            || !whole
                .bytes()
                .chain(fraction.bytes())
                .all(|c| c.is_ascii_digit())
        {
            return Err(invalid);
        }
        let percent = value.parse::<f64>().map_err(|_| invalid)?;
        if percent > 100. {
            return Err(invalid);
        }
        Ok(Self::Percent(percent))
    }
}

impl Dimension {
    pub(super) fn length(self) -> Length {
        match self {
            Self::Pixels(n) => px(n.into()).into(),
            Self::Percent(n) => relative((n / 100.) as f32).into(),
            Self::Auto => Length::Auto,
        }
    }

    // The SVG sits inside an already-sized wrapper. Never apply the
    // percentage a second time to the inner graphic.
    pub(super) fn icon(self) -> Length {
        match self {
            Self::Pixels(_) => self.length(),
            Self::Percent(_) => relative(1.).into(),
            Self::Auto => px(24.).into(),
        }
    }
}

/// Padding: a length that cannot be automatic.
#[derive(Clone, Copy, Deserialize)]
#[serde(try_from = "Dimension")]
pub(super) struct Space(pub(super) DefiniteLength);

impl TryFrom<Dimension> for Space {
    type Error = &'static str;

    fn try_from(length: Dimension) -> Result<Self, Self::Error> {
        match length.length() {
            Length::Definite(length) => Ok(Self(length)),
            Length::Auto => Err("padding cannot be automatic"),
        }
    }
}

/// An inset or margin: signed pixels, a percentage or automatic.
#[derive(Clone, Copy, Deserialize)]
#[serde(untagged)]
enum Edge {
    Pixels(i32),
    Relative(Dimension),
}

impl Edge {
    fn length(self) -> Length {
        match self {
            Self::Pixels(n) => px(n as f32).into(),
            Self::Relative(length) => length.length(),
        }
    }
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum WhiteSpace {
    Normal,
    Nowrap,
}

#[derive(Deserialize)]
pub(super) struct Geometry {
    min_width: Option<Dimension>,
    min_height: Option<Dimension>,
    max_width: Option<Dimension>,
    max_height: Option<Dimension>,
    left: Option<Edge>,
    top: Option<Edge>,
    right: Option<Edge>,
    bottom: Option<Edge>,
    margin: Option<Edge>,
    margin_x: Option<Edge>,
    margin_y: Option<Edge>,
    margin_left: Option<Edge>,
    margin_right: Option<Edge>,
    margin_top: Option<Edge>,
    margin_bottom: Option<Edge>,
    flex_basis: Option<Dimension>,
    flex_shrink: Option<f32>,
    font_size: Option<NonZeroU16>,
    line_height: Option<NonZeroU16>,
    white_space: Option<WhiteSpace>,
}

impl Geometry {
    pub(super) fn checked<'de, D: Deserializer<'de>>(input: D) -> Result<Self, D::Error> {
        let style = Self::deserialize(input)?;
        for (min, max) in [
            (style.min_width, style.max_width),
            (style.min_height, style.max_height),
        ] {
            let reversed = match (min, max) {
                (Some(Dimension::Pixels(a)), Some(Dimension::Pixels(b))) => a > b,
                (Some(Dimension::Percent(a)), Some(Dimension::Percent(b))) => a > b,
                _ => false,
            };
            if reversed {
                return Err(D::Error::custom("inverted dimension bounds"));
            }
        }
        let edges = [
            style.left,
            style.top,
            style.right,
            style.bottom,
            style.margin,
            style.margin_x,
            style.margin_y,
            style.margin_left,
            style.margin_right,
            style.margin_top,
            style.margin_bottom,
        ];
        if edges
            .into_iter()
            .flatten()
            .any(|edge| matches!(edge, Edge::Pixels(n) if n.unsigned_abs() > 65_535))
        {
            return Err(D::Error::custom("invalid inset or margin"));
        }
        if style
            .flex_shrink
            .is_some_and(|n| !(0.0..=65_535.).contains(&n))
        {
            return Err(D::Error::custom("invalid flex shrink"));
        }
        Ok(style)
    }

    pub(super) fn apply(&self, el: Div) -> Div {
        let absolute = self.left.is_some()
            || self.top.is_some()
            || self.right.is_some()
            || self.bottom.is_some();
        el.when(absolute, |e| e.absolute())
            .when_some(self.left, |e, n| e.left(n.length()))
            .when_some(self.top, |e, n| e.top(n.length()))
            .when_some(self.right, |e, n| e.right(n.length()))
            .when_some(self.bottom, |e, n| e.bottom(n.length()))
            .when_some(self.margin, |e, n| e.m(n.length()))
            .when_some(self.margin_x, |e, n| e.mx(n.length()))
            .when_some(self.margin_y, |e, n| e.my(n.length()))
            .when_some(self.margin_left, |e, n| e.ml(n.length()))
            .when_some(self.margin_right, |e, n| e.mr(n.length()))
            .when_some(self.margin_top, |e, n| e.mt(n.length()))
            .when_some(self.margin_bottom, |e, n| e.mb(n.length()))
            .when_some(self.min_width, |e, n| e.min_w(n.length()))
            .when_some(self.min_height, |e, n| e.min_h(n.length()))
            .when_some(self.max_width, |e, n| e.max_w(n.length()))
            .when_some(self.max_height, |e, n| e.max_h(n.length()))
            .when_some(self.flex_basis, |e, n| e.flex_basis(n.length()))
            .when_some(self.flex_shrink, |e, n| e.flex_shrink(n))
            .when_some(self.font_size, |e, n| e.text_size(px(n.get().into())))
            .when_some(self.line_height, |e, n| e.line_height(px(n.get().into())))
            .when_some(self.white_space, |e, mode| match mode {
                WhiteSpace::Normal => e.whitespace_normal(),
                WhiteSpace::Nowrap => e.whitespace_nowrap(),
            })
    }
}
