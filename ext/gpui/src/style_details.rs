use super::{Clipping, brush, geometry::Space, weight::Weight};
use gpui::{
    AbsoluteLength, AlignContent, AlignSelf, BorderStyle, CursorStyle, Div, FontFallbacks,
    FontFeatures, FontWeight, GridTemplateMinSize, Overflow, StrikethroughStyle, TextOverflow,
    UnderlineStyle, prelude::*, px,
};
use serde::Deserialize;
use std::num::NonZeroU16;
use std::sync::Arc;

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum Cursor {
    Arrow,
    Text,
    Crosshair,
    ClosedHand,
    OpenHand,
    PointingHand,
    ResizeLeft,
    ResizeRight,
    ResizeLeftRight,
    ResizeUp,
    ResizeDown,
    ResizeUpDown,
    ResizeUpLeftDownRight,
    ResizeUpRightDownLeft,
    ResizeColumn,
    ResizeRow,
    VerticalText,
    NotAllowed,
    DragLink,
    DragCopy,
    ContextMenu,
}

impl From<Cursor> for CursorStyle {
    fn from(cursor: Cursor) -> Self {
        match cursor {
            Cursor::Arrow => Self::Arrow,
            Cursor::Text => Self::IBeam,
            Cursor::Crosshair => Self::Crosshair,
            Cursor::ClosedHand => Self::ClosedHand,
            Cursor::OpenHand => Self::OpenHand,
            Cursor::PointingHand => Self::PointingHand,
            Cursor::ResizeLeft => Self::ResizeLeft,
            Cursor::ResizeRight => Self::ResizeRight,
            Cursor::ResizeLeftRight => Self::ResizeLeftRight,
            Cursor::ResizeUp => Self::ResizeUp,
            Cursor::ResizeDown => Self::ResizeDown,
            Cursor::ResizeUpDown => Self::ResizeUpDown,
            Cursor::ResizeUpLeftDownRight => Self::ResizeUpLeftDownRight,
            Cursor::ResizeUpRightDownLeft => Self::ResizeUpRightDownLeft,
            Cursor::ResizeColumn => Self::ResizeColumn,
            Cursor::ResizeRow => Self::ResizeRow,
            Cursor::VerticalText => Self::IBeamCursorForVerticalLayout,
            Cursor::NotAllowed => Self::OperationNotAllowed,
            Cursor::DragLink => Self::DragLink,
            Cursor::DragCopy => Self::DragCopy,
            Cursor::ContextMenu => Self::ContextualMenu,
        }
    }
}

impl Weight {
    pub(super) fn font(self) -> FontWeight {
        match self {
            Self::Thin => FontWeight::THIN,
            Self::ExtraLight => FontWeight::EXTRA_LIGHT,
            Self::Light => FontWeight::LIGHT,
            Self::Normal => FontWeight::NORMAL,
            Self::Medium => FontWeight::MEDIUM,
            Self::Semibold => FontWeight::SEMIBOLD,
            Self::Bold => FontWeight::BOLD,
            Self::ExtraBold => FontWeight::EXTRA_BOLD,
            Self::Black => FontWeight::BLACK,
        }
    }

    /// A text label's default weight, which leaves an inherited weight alone.
    pub(super) fn label(self) -> Option<FontWeight> {
        (self != Self::Normal).then(|| self.font())
    }
}

/// `true` cuts the end of the text, as it always has.
#[derive(Clone, Copy, Deserialize)]
#[serde(untagged)]
pub(super) enum Truncation {
    Flag(bool),
    Side(Side),
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum Side {
    Start,
    Middle,
    End,
}

impl Truncation {
    pub(super) fn enabled(self) -> bool {
        !matches!(self, Self::Flag(false))
    }

    pub(super) fn apply(self, el: Div, clamped: bool) -> Div {
        if !self.enabled() {
            return el;
        }
        let mut el = if clamped {
            el.text_ellipsis()
        } else {
            el.truncate()
        };
        let mark = "…".into();
        match self {
            Self::Side(Side::Start) => {
                el.text_style().text_overflow = Some(TextOverflow::TruncateStart(mark));
            }
            Self::Side(Side::Middle) => {
                el.text_style().text_overflow = Some(TextOverflow::TruncateMiddle(mark));
            }
            _ => {}
        }
        el
    }
}

#[derive(Clone, Copy, Deserialize)]
#[serde(untagged)]
pub(super) enum Wrapping {
    Flag(bool),
    Direction(WrapDirection),
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum WrapDirection {
    Reverse,
}

impl Wrapping {
    pub(super) fn apply(self, el: Div) -> Div {
        match self {
            Self::Flag(true) => el.flex_wrap(),
            Self::Flag(false) => el.flex_nowrap(),
            Self::Direction(WrapDirection::Reverse) => el.flex_wrap_reverse(),
        }
    }
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Line {
    Solid,
    Dashed,
}

#[derive(Clone, Copy, Deserialize, PartialEq)]
#[serde(rename_all = "snake_case")]
enum Stroke {
    Solid,
    Wavy,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Position {
    Relative,
    Absolute,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum OwnAlign {
    Start,
    Center,
    End,
    Stretch,
    Baseline,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum LineAlign {
    Start,
    Center,
    End,
    Stretch,
    Between,
    Around,
    Evenly,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Minimum {
    Zero,
    MinContent,
    MaxContent,
}

impl From<Minimum> for GridTemplateMinSize {
    fn from(minimum: Minimum) -> Self {
        match minimum {
            Minimum::Zero => Self::Zero,
            Minimum::MinContent => Self::MinContent,
            Minimum::MaxContent => Self::MaxContent,
        }
    }
}

/// Less common options. Each overrides the general option it refines.
#[derive(Deserialize)]
pub(super) struct Details {
    cursor: Option<Cursor>,
    padding_left: Option<Space>,
    padding_right: Option<Space>,
    padding_top: Option<Space>,
    padding_bottom: Option<Space>,
    border_width_left: Option<u16>,
    border_width_right: Option<u16>,
    border_width_top: Option<u16>,
    border_width_bottom: Option<u16>,
    border_style: Option<Line>,
    radius_top_left: Option<u16>,
    radius_top_right: Option<u16>,
    radius_bottom_left: Option<u16>,
    radius_bottom_right: Option<u16>,
    position: Option<Position>,
    aspect_ratio: Option<f32>,
    align_self: Option<OwnAlign>,
    align_content: Option<LineAlign>,
    gap_x: Option<u16>,
    gap_y: Option<u16>,
    reverse: Option<bool>,
    overflow_x: Option<Clipping>,
    overflow_y: Option<Clipping>,
    scrollbar_width: Option<u16>,
    visible: Option<bool>,
    weight: Option<Weight>,
    grid_column_min: Option<Minimum>,
    grid_row_min: Option<Minimum>,
    italic: Option<super::fonts::Slant>,
    font_features: Option<Vec<(String, u32)>>,
    font_fallbacks: Option<Vec<String>>,
    text_background: Option<brush::Color>,
    decoration_color: Option<brush::Color>,
    decoration_style: Option<Stroke>,
    decoration_width: Option<NonZeroU16>,
}

impl Details {
    /// The width of sides without their own value. Naming one side leaves the others bare.
    pub(super) fn border_width(&self, general: Option<f32>) -> f32 {
        general.unwrap_or(if self.has_border_side() { 0. } else { 1. })
    }

    pub(super) fn has_border_side(&self) -> bool {
        [
            self.border_width_left,
            self.border_width_right,
            self.border_width_top,
            self.border_width_bottom,
        ]
        .iter()
        .any(Option::is_some)
    }

    pub(super) fn cursor(&self) -> Option<CursorStyle> {
        self.cursor.map(Into::into)
    }

    /// Call after the element's direction is set.
    pub(super) fn direct(&self, el: Div) -> Div {
        use gpui::FlexDirection::{Column, ColumnReverse, Row, RowReverse};

        let mut el = el;
        if self.reverse == Some(true) {
            let direction = &mut el.style().flex_direction;
            *direction = match direction.take() {
                None | Some(Row) => Some(RowReverse),
                Some(Column) => Some(ColumnReverse),
                reversed => reversed,
            };
        }
        el
    }

    pub(super) fn apply(&self, el: Div, bordered: bool) -> Div {
        let el = el
            .when_some(self.cursor(), |e, cursor| e.cursor(cursor))
            .when_some(self.padding_left, |e, n| e.pl(n.0))
            .when_some(self.padding_right, |e, n| e.pr(n.0))
            .when_some(self.padding_top, |e, n| e.pt(n.0))
            .when_some(self.padding_bottom, |e, n| e.pb(n.0))
            .when(bordered, |e| self.border_sides(e))
            .when_some(self.radius_top_left, |e, n| e.rounded_tl(px16(n)))
            .when_some(self.radius_top_right, |e, n| e.rounded_tr(px16(n)))
            .when_some(self.radius_bottom_left, |e, n| e.rounded_bl(px16(n)))
            .when_some(self.radius_bottom_right, |e, n| e.rounded_br(px16(n)))
            .when_some(self.position, |e, position| match position {
                Position::Relative => e.relative(),
                Position::Absolute => e.absolute(),
            })
            .when_some(self.aspect_ratio, |e, ratio| e.aspect_ratio(ratio))
            .map(|e| self.gaps(e))
            .when_some(self.scrollbar_width, |e, n| {
                e.scrollbar_width(AbsoluteLength::Pixels(px16(n)))
            })
            .when_some(self.visible, |e, visible| {
                if visible { e.visible() } else { e.invisible() }
            })
            .when_some(self.weight, |e, weight| e.font_weight(weight.font()))
            .when_some(self.italic, |mut e, slant| {
                e.text_style().font_style = Some(slant.into());
                e
            })
            .when_some(self.font_features.as_ref(), |e, features| {
                e.font_features(FontFeatures(Arc::new(features.clone())))
            })
            .when_some(self.text_background, |e, color| e.text_bg(color.0));
        self.refine(el)
    }

    pub(super) fn gaps(&self, el: Div) -> Div {
        el.when_some(self.gap_x, |e, n| e.gap_x(px16(n)))
            .when_some(self.gap_y, |e, n| e.gap_y(px16(n)))
    }

    pub(super) fn border_sides(&self, el: Div) -> Div {
        el.when_some(self.border_width_left, |e, n| e.border_l(px16(n)))
            .when_some(self.border_width_right, |e, n| e.border_r(px16(n)))
            .when_some(self.border_width_top, |e, n| e.border_t(px16(n)))
            .when_some(self.border_width_bottom, |e, n| e.border_b(px16(n)))
    }

    /// Options GPUI has no plain setter for.
    fn refine(&self, mut el: Div) -> Div {
        let clip = |clipping| match clipping {
            Clipping::Visible => Overflow::Visible,
            Clipping::Hidden => Overflow::Hidden,
        };
        let style = el.style();
        if let Some(line) = self.border_style {
            style.border_style = Some(match line {
                Line::Solid => BorderStyle::Solid,
                Line::Dashed => BorderStyle::Dashed,
            });
        }
        for (minimum, tracks) in [
            (self.grid_column_min, &mut style.grid_cols),
            (self.grid_row_min, &mut style.grid_rows),
        ] {
            if let (Some(minimum), Some(tracks)) = (minimum, tracks) {
                tracks.min_size = minimum.into();
            }
        }
        if let Some(own) = self.align_self {
            style.align_self = Some(match own {
                OwnAlign::Start => AlignSelf::Start,
                OwnAlign::Center => AlignSelf::Center,
                OwnAlign::End => AlignSelf::End,
                OwnAlign::Stretch => AlignSelf::Stretch,
                OwnAlign::Baseline => AlignSelf::Baseline,
            });
        }
        if let Some(lines) = self.align_content {
            style.align_content = Some(match lines {
                LineAlign::Start => AlignContent::Start,
                LineAlign::Center => AlignContent::Center,
                LineAlign::End => AlignContent::End,
                LineAlign::Stretch => AlignContent::Stretch,
                LineAlign::Between => AlignContent::SpaceBetween,
                LineAlign::Around => AlignContent::SpaceAround,
                LineAlign::Evenly => AlignContent::SpaceEvenly,
            });
        }
        if let Some(clipping) = self.overflow_x {
            style.overflow.x = Some(clip(clipping));
        }
        if let Some(clipping) = self.overflow_y {
            style.overflow.y = Some(clip(clipping));
        }
        let text = el.text_style();
        if let Some(fonts) = &self.font_fallbacks {
            text.font_fallbacks = Some(FontFallbacks::from_fonts(fonts.clone()));
        }
        // These refine the decoration this style sets; alone they draw nothing.
        let color = self.decoration_color.map(|color| color.0.into());
        let thickness = self.decoration_width.map(|n| px16(n.get()));
        if let Some(line) = text.underline.take() {
            text.underline = Some(UnderlineStyle {
                thickness: thickness.unwrap_or(line.thickness),
                color: color.or(line.color),
                wavy: self
                    .decoration_style
                    .map_or(line.wavy, |stroke| stroke == Stroke::Wavy),
            });
        }
        if let Some(line) = text.strikethrough.take() {
            text.strikethrough = Some(StrikethroughStyle {
                thickness: thickness.unwrap_or(line.thickness),
                color: color.or(line.color),
            });
        }
        el
    }
}

fn px16(n: u16) -> gpui::Pixels {
    px(f32::from(n))
}
