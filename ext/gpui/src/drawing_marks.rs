use super::*;

const MAX_SVG: usize = 262_144;
const MAX_FAILURES: usize = 64;

type Attempt = (SharedString, Size<i32>);

thread_local! {
    /// GPUI forgets a failed icon, so it would be read and reported again on every paint.
    static FAILED: std::cell::RefCell<Vec<Attempt>> = const { std::cell::RefCell::new(Vec::new()) };
}

fn size_ok(value: f64) -> bool {
    value as f32 > 0. && value <= MAX_COORD
}

fn color_ok(color: u32) -> bool {
    color <= 0xffffff
}

/// Widths are top, right, bottom and left.
#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Border {
    widths: [f64; 4],
    color: u32,
    dashed: bool,
}

impl Border {
    pub(super) fn valid(&self) -> bool {
        color_ok(self.color)
            && self.widths.iter().all(|n| (0.0..=MAX_COORD).contains(n))
            && self.widths.iter().any(|&n| n > 0.)
    }

    pub(super) fn apply(&self, mut quad: PaintQuad, opacity: f32) -> PaintQuad {
        let [top, right, bottom, left] = self.widths.map(|n| px(n as f32));
        quad.border_widths = Edges {
            top,
            right,
            bottom,
            left,
        };
        quad.border_color = rgb(self.color).opacity(opacity).into();
        quad.border_style = if self.dashed {
            BorderStyle::Dashed
        } else {
            BorderStyle::Solid
        };
        quad
    }
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Side {
    Underline,
    Strikethrough,
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Decoration {
    line: Side,
    width: f64,
    wavy: bool,
    color: Option<u32>,
}

impl Decoration {
    pub(super) fn valid(&self) -> bool {
        size_ok(self.width)
            && self.color.is_none_or(color_ok)
            && !(self.wavy && matches!(self.line, Side::Strikethrough))
    }

    pub(super) fn apply(&self, run: &mut TextRun, opacity: f32) {
        let color = Some(
            self.color
                .map_or(run.color, |color| rgb(color).opacity(opacity).into()),
        );
        let thickness = px(self.width as f32);
        match self.line {
            Side::Underline => {
                run.underline = Some(UnderlineStyle {
                    thickness,
                    color,
                    wavy: self.wavy,
                });
            }
            Side::Strikethrough => {
                run.strikethrough = Some(StrikethroughStyle { thickness, color });
            }
        }
    }
}

#[derive(Clone, Deserialize)]
pub(super) struct Underline {
    x: f64,
    y: f64,
    width: f64,
    thickness: f64,
    wavy: bool,
    color: u32,
    #[serde(default = "opaque", deserialize_with = "read_opacity")]
    opacity: f64,
}

impl Underline {
    pub(super) fn valid(&self) -> bool {
        self.x.abs() <= MAX_COORD
            && self.y.abs() <= MAX_COORD
            && size_ok(self.width)
            && size_ok(self.thickness)
            && color_ok(self.color)
    }

    pub(super) fn paint(&self, window: &mut Window, origin: Point<Pixels>) {
        window.paint_underline(
            origin + point(px(self.x as f32), px(self.y as f32)),
            px(self.width as f32),
            &UnderlineStyle {
                thickness: px(self.thickness as f32),
                color: Some(rgb(self.color).opacity(self.opacity as f32).into()),
                wavy: self.wavy,
            },
        );
    }
}

#[derive(Clone, Deserialize)]
pub(super) struct Icon {
    #[serde(flatten)]
    area: PaintBox,
    /// Also the key of the rasterized mask, so equal icons share one.
    source: SharedString,
    color: u32,
    #[serde(default)]
    rotation: f64,
    #[serde(default = "opaque", deserialize_with = "read_opacity")]
    opacity: f64,
}

impl Icon {
    pub(super) fn valid(&self) -> bool {
        self.area.valid()
            && (1..=MAX_SVG).contains(&self.source.len())
            && color_ok(self.color)
            && (-360.0..=360.).contains(&self.rotation)
    }

    pub(super) fn paint(&self, window: &mut Window, origin: Point<Pixels>, cx: &App) {
        let area = self.area.bounds(origin);
        let scale = window.scale_factor();
        let count = |side: Pixels| (f32::from(side) * scale).round() as i32;
        // Too thin to see, and GPUI cannot rasterize it.
        if count(area.size.width) < 1 || count(area.size.height) < 1 {
            return;
        }
        // Both edges of a thin box can snap to one pixel line. Keep one pixel then.
        let corner = window.pixel_snap_point(area.origin);
        let end = window.pixel_snap_point(area.bottom_right());
        let least = px(1. / scale);
        let area = Bounds::new(
            corner,
            size((end.x - corner.x).max(least), (end.y - corner.y).max(least)),
        );
        let pixels = area.size.map(count);
        let attempt = (self.source.clone(), pixels);
        if FAILED.with_borrow(|failed| failed.contains(&attempt)) {
            return;
        }
        let turn = if self.rotation == 0. {
            TransformationMatrix::unit()
        } else {
            let center = area.center().scale(window.scale_factor());
            TransformationMatrix::unit()
                .translate(center)
                .rotate(radians((self.rotation as f32).to_radians()))
                .translate(center.map(|n| -n))
        };
        let color = rgb(self.color).opacity(self.opacity as f32).into();
        if let Err(err) = window.paint_svg(
            area,
            self.source.clone(),
            Some(self.source.as_bytes()),
            turn,
            color,
            cx,
        ) {
            eprintln!("GPUI canvas SVG: {err}");
            FAILED.with_borrow_mut(|failed| {
                if failed.len() == MAX_FAILURES {
                    failed.remove(0);
                }
                failed.push(attempt);
            });
        }
    }
}
