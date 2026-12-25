use gpui::{prelude::*, *};
use serde::Deserialize;

#[path = "drawing_marks.rs"]
mod drawing_marks;
#[path = "drawing_path.rs"]
mod drawing_path;

#[derive(Clone, Deserialize)]
pub struct Drawing {
    width: f32,
    height: f32,
    #[serde(deserialize_with = "read_shapes")]
    shapes: Vec<Shape>,
}

#[derive(Clone, Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
enum Shape {
    Image(Picture),
    /// Shapes keep the coordinates of the canvas.
    Clip {
        #[serde(flatten)]
        area: PaintBox,
        #[serde(deserialize_with = "read_shapes")]
        shapes: Vec<Shape>,
    },
    /// One batch above the shapes before it.
    Layer {
        #[serde(deserialize_with = "read_shapes")]
        shapes: Vec<Shape>,
    },
    Svg(drawing_marks::Icon),
    Underline(drawing_marks::Underline),
    Text(Label),
    Path(drawing_path::Outline),
    Polyline {
        points: Vec<[f32; 2]>,
        color: u32,
        width: f32,
        dash: Option<Vec<f64>>,
        line: Option<drawing_path::Line>,
        #[serde(default = "opaque", deserialize_with = "read_opacity")]
        opacity: f64,
    },
    Polygon {
        points: Vec<[f32; 2]>,
        color: u32,
        fill_rule: Option<drawing_path::Rule>,
        #[serde(default = "opaque", deserialize_with = "read_opacity")]
        opacity: f64,
    },
    Rect {
        #[serde(flatten)]
        area: PaintBox,
        color: Option<u32>,
        border: Option<drawing_marks::Border>,
        #[serde(default = "opaque")]
        opacity: f64,
    },
    Gradient {
        #[serde(flatten)]
        area: PaintBox,
        #[serde(flatten)]
        ramp: Ramp,
    },
    #[serde(rename = "gradient_polygon")]
    GradientPolygon {
        #[serde(deserialize_with = "read_vertices")]
        points: Vec<[f32; 2]>,
        fill_rule: Option<drawing_path::Rule>,
        #[serde(flatten)]
        ramp: Ramp,
    },
    Pattern {
        #[serde(flatten)]
        area: PaintBox,
        color: u32,
        stripe: f64,
        gap: f64,
        #[serde(default = "opaque", deserialize_with = "read_opacity")]
        opacity: f64,
    },
    Shadow {
        #[serde(flatten)]
        area: PaintBox,
        color: u32,
        dx: f64,
        dy: f64,
        blur: f64,
        spread: f64,
        opacity: f64,
        inset: bool,
    },
    Circle {
        x: f32,
        y: f32,
        radius: f32,
        color: u32,
        #[serde(default = "opaque", deserialize_with = "read_opacity")]
        opacity: f64,
    },
    Line {
        x: f32,
        y: f32,
        x2: f32,
        y2: f32,
        width: f32,
        color: u32,
        line: Option<drawing_path::Line>,
        #[serde(default = "opaque", deserialize_with = "read_opacity")]
        opacity: f64,
    },
}

/// Encoded bytes stretched over a box. Only the first frame is drawn.
#[derive(Deserialize)]
struct PictureWire {
    #[serde(flatten)]
    area: PaintBox,
    data: String,
    #[serde(default = "opaque", deserialize_with = "read_opacity")]
    opacity: f64,
    #[serde(default)]
    grayscale: bool,
}

#[derive(Clone, Deserialize)]
#[serde(from = "PictureWire")]
struct Picture {
    area: PaintBox,
    /// Nothing when the bytes cannot be read. One bad file must not close the window.
    image: Option<std::sync::Arc<RenderImage>>,
    grayscale: bool,
}

impl From<PictureWire> for Picture {
    fn from(wire: PictureWire) -> Self {
        Self {
            image: super::canvas_image::load(&wire.data, wire.opacity as f32),
            area: wire.area,
            grayscale: wire.grayscale,
        }
    }
}

// Validate before narrowing to f32: e.g. 16_777_217 rounds back into range.
const MAX_COORD: f64 = 16_777_216.;

fn read_opacity<'de, D: serde::Deserializer<'de>>(decoder: D) -> Result<f64, D::Error> {
    let value = f64::deserialize(decoder)?;
    if !(0.0..=1.0).contains(&value) {
        return Err(serde::de::Error::custom("invalid shape opacity"));
    }
    Ok(value)
}

fn opaque() -> f64 {
    1.
}

#[derive(Clone, Deserialize)]
struct PaintBox {
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    #[serde(default)]
    radius: f64,
}

impl PaintBox {
    fn valid(&self) -> bool {
        self.x.abs() <= MAX_COORD
            && self.y.abs() <= MAX_COORD
            && [self.width, self.height]
                .iter()
                .all(|&v| v as f32 > 0. && v <= MAX_COORD)
            && (0.0..=MAX_COORD).contains(&self.radius)
    }

    fn bounds(&self, origin: Point<Pixels>) -> Bounds<Pixels> {
        Bounds::new(
            origin + point(px(self.x as f32), px(self.y as f32)),
            size(px(self.width as f32), px(self.height as f32)),
        )
    }

    fn corners(&self) -> Corners<Pixels> {
        Corners::all(px(self.radius.min(self.width.min(self.height) / 2.) as f32))
    }

    fn paint(&self, window: &mut Window, origin: Point<Pixels>, background: impl Into<Background>) {
        window.paint_quad(fill(self.bounds(origin), background).corner_radii(self.corners()));
    }
}

#[derive(Clone, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Interpolation {
    Srgb,
    Oklab,
}

#[derive(Clone, Deserialize)]
struct Ramp {
    color: u32,
    to: u32,
    angle: f64,
    start: f64,
    stop: f64,
    space: Interpolation,
    #[serde(default = "opaque", deserialize_with = "read_opacity")]
    opacity: f64,
    #[serde(default = "opaque", deserialize_with = "read_opacity")]
    from_opacity: f64,
    #[serde(default = "opaque", deserialize_with = "read_opacity")]
    to_opacity: f64,
}

impl Ramp {
    fn valid(&self) -> bool {
        self.color <= 0xffffff
            && self.to <= 0xffffff
            && (0.0..=360.).contains(&self.angle)
            && (0.0..=1.).contains(&self.start)
            && (self.start..=1.).contains(&self.stop)
    }

    fn background(&self) -> Background {
        linear_gradient(
            self.angle as f32,
            linear_color_stop(
                rgb(self.color).opacity((self.opacity * self.from_opacity) as f32),
                self.start as f32,
            ),
            linear_color_stop(
                rgb(self.to).opacity((self.opacity * self.to_opacity) as f32),
                self.stop as f32,
            ),
        )
        .color_space(match self.space {
            Interpolation::Srgb => ColorSpace::Srgb,
            Interpolation::Oklab => ColorSpace::Oklab,
        })
    }
}

fn read_vertices<'de, D: serde::Deserializer<'de>>(decoder: D) -> Result<Vec<[f32; 2]>, D::Error> {
    let points = Vec::<[f64; 2]>::deserialize(decoder)?;
    if !(3..=4096).contains(&points.len()) || !points.iter().flatten().all(|v| v.abs() <= MAX_COORD)
    {
        return Err(serde::de::Error::custom("invalid gradient polygon"));
    }
    Ok(points
        .into_iter()
        .map(|[x, y]| [x as f32, y as f32])
        .collect())
}

fn read_shapes<'de, D: serde::Deserializer<'de>>(decoder: D) -> Result<Vec<Shape>, D::Error> {
    let shapes = Vec::<Shape>::deserialize(decoder)?;
    for shape in &shapes {
        let valid = match shape {
            Shape::Image(picture) => picture.area.valid(),
            Shape::Clip { area, .. } => area.valid(),
            Shape::Rect {
                area,
                color,
                border,
                opacity,
            } => {
                area.valid()
                    && (color.is_some() || border.is_some())
                    && color.is_none_or(|color| color <= 0xffffff)
                    && border.as_ref().is_none_or(drawing_marks::Border::valid)
                    && (0.0..=1.).contains(opacity)
            }
            Shape::Svg(icon) => icon.valid(),
            Shape::Underline(line) => line.valid(),
            Shape::Gradient { area, ramp } => area.valid() && ramp.valid(),
            Shape::GradientPolygon { ramp, .. } => ramp.valid(),
            Shape::Pattern {
                area,
                color,
                stripe,
                gap,
                ..
            } => {
                // pattern_slash packs 255x-scaled distances into a u32.
                area.valid()
                    && *color <= 0xffffff
                    && (0.01..=255.).contains(stripe)
                    && (0.01..=255.).contains(gap)
            }
            Shape::Shadow {
                area,
                color,
                dx,
                dy,
                blur,
                spread,
                opacity,
                ..
            } => {
                area.valid()
                    && *color <= 0xffffff
                    && dx.abs() <= MAX_COORD
                    && dy.abs() <= MAX_COORD
                    && spread.abs() <= MAX_COORD
                    && (0.0..=MAX_COORD).contains(blur)
                    && (0.0..=1.).contains(opacity)
            }
            Shape::Path(outline) => outline.valid(),
            Shape::Polyline {
                points,
                color,
                width,
                dash,
                ..
            } => {
                (2..=4096).contains(&points.len())
                    && points.iter().flatten().all(|n| n.abs() <= MAX_COORD as f32)
                    && *color <= 0xffffff
                    && *width > 0.
                    && *width <= MAX_COORD as f32
                    && dash.as_deref().is_none_or(drawing_path::valid_dash)
            }
            _ => true,
        };
        if !valid {
            return Err(serde::de::Error::custom("invalid canvas paint"));
        }
    }
    Ok(shapes)
}

// allium:GPUI/CanvasLabel
#[derive(Clone, Deserialize)]
#[serde(try_from = "WireLabel")]
struct Label(WireLabel);

#[derive(Clone, Copy, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
enum Alignment {
    #[default]
    Left,
    Center,
    Right,
}

#[derive(Clone, Copy, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
enum Overflow {
    #[default]
    Visible,
    Clip,
    Ellipsis,
}

#[derive(Clone, Deserialize)]
struct WireLabel {
    x: f64,
    y: f64,
    content: String,
    size: u16,
    color: u32,
    #[serde(default = "opaque", deserialize_with = "read_opacity")]
    opacity: f64,
    width: Option<f64>,
    #[serde(default)]
    align: Alignment,
    #[serde(default)]
    overflow: Overflow,
    decoration: Option<drawing_marks::Decoration>,
}

impl TryFrom<WireLabel> for Label {
    type Error = &'static str;

    fn try_from(label: WireLabel) -> Result<Self, Self::Error> {
        if !(1..=4096).contains(&label.content.len())
            || label
                .content
                .chars()
                .any(|c| c.is_control() || matches!(c, '\u{2028}' | '\u{2029}'))
            || !(1..=256).contains(&label.size)
            || label.color > 0xffffff
            || label.decoration.as_ref().is_some_and(|line| !line.valid())
            || match label.width {
                Some(width) => width as f32 <= 0. || width > MAX_COORD,
                None => {
                    !matches!(label.align, Alignment::Left)
                        || !matches!(label.overflow, Overflow::Visible)
                }
            }
            || ![label.x, label.y].iter().all(|v| v.abs() <= MAX_COORD)
        {
            return Err("invalid canvas label");
        }
        Ok(Self(label))
    }
}

impl Drawing {
    pub fn element(&self) -> AnyElement {
        let drawing = self.clone();
        let surface = canvas(
            |_, _, _| (),
            move |bounds, _, window, cx| drawing.paint(bounds, window, cx),
        )
        .size_full();
        div()
            .w(px(self.width))
            .h(px(self.height))
            .flex_none()
            .overflow_hidden()
            .child(surface)
            .into_any_element()
    }

    pub(super) fn paint(self, bounds: Bounds<Pixels>, window: &mut Window, cx: &mut App) {
        let at = |x, y| bounds.origin + point(px(x), px(y));
        let paint = |points: Vec<[f32; 2]>,
                     color: Background,
                     mut path: PathBuilder,
                     closed: bool,
                     window: &mut Window| {
            for (index, [x, y]) in points.into_iter().enumerate() {
                if index == 0 {
                    path.move_to(at(x, y));
                } else {
                    path.line_to(at(x, y));
                }
            }
            if closed {
                path.close();
            }
            match path.build() {
                Ok(path) => window.paint_path(path, color),
                Err(err) => eprintln!("GPUI canvas path: {err}"),
            }
        };
        for shape in self.shapes {
            match shape {
                Shape::Path(outline) => outline.paint(bounds.origin, window),
                Shape::Image(picture) => {
                    let area = picture.area.bounds(bounds.origin);
                    if let Some(image) = picture.image
                        && let Err(err) = window.paint_image(
                            area,
                            area,
                            picture.area.corners(),
                            image,
                            0,
                            picture.grayscale,
                        )
                    {
                        eprintln!("GPUI canvas image: {err}");
                    }
                }
                Shape::Clip { area, shapes } => {
                    let mask = ContentMask {
                        bounds: area.bounds(bounds.origin),
                    };
                    let inner = Drawing {
                        width: self.width,
                        height: self.height,
                        shapes,
                    };
                    window.with_content_mask(Some(mask), |window| inner.paint(bounds, window, cx));
                }
                Shape::Layer { shapes } => {
                    let inner = Drawing {
                        width: self.width,
                        height: self.height,
                        shapes,
                    };
                    window.paint_layer(|window| inner.paint(bounds, window, cx));
                }
                Shape::Svg(icon) => icon.paint(window, bounds.origin, cx),
                Shape::Underline(line) => line.paint(window, bounds.origin),
                Shape::Text(Label(label)) => {
                    let mut run = TextRun {
                        len: label.content.len(),
                        font: window.text_style().font(),
                        color: rgb(label.color).opacity(label.opacity as f32).into(),
                        background_color: None,
                        underline: None,
                        strikethrough: None,
                    };
                    if let Some(line) = &label.decoration {
                        line.apply(&mut run, label.opacity as f32);
                    }
                    let height = px(label.size.into());
                    let width = label.width.map(|width| px(width as f32));
                    let origin = at(label.x as f32, label.y as f32);
                    let align = match label.align {
                        Alignment::Left => TextAlign::Left,
                        Alignment::Center => TextAlign::Center,
                        Alignment::Right => TextAlign::Right,
                    };
                    let runs = [run];
                    let (content, runs) = match (width, label.overflow) {
                        (Some(width), Overflow::Ellipsis) => cx
                            .text_system()
                            .line_wrapper(runs[0].font.clone(), height)
                            .truncate_line(
                                label.content.into(),
                                width,
                                "…",
                                &runs,
                                TruncateFrom::End,
                            ),
                        _ => (label.content.into(), std::borrow::Cow::Borrowed(&runs[..])),
                    };
                    let line = window
                        .text_system()
                        .shape_line(content, height, &runs, None);
                    // Only the width clips; descenders reach below the font size.
                    let mask = width
                        .filter(|_| !matches!(label.overflow, Overflow::Visible))
                        .map(|width| ContentMask {
                            bounds: Bounds::new(
                                point(origin.x, origin.y - height),
                                size(width, height * 3.),
                            ),
                        });
                    window.with_content_mask(mask, |window| {
                        if let Err(err) = line.paint(origin, height, align, width, window, cx) {
                            eprintln!("GPUI canvas label: {err}");
                        }
                    });
                }
                Shape::Polyline {
                    points,
                    color,
                    width,
                    dash,
                    line,
                    opacity,
                } => paint(
                    points,
                    rgb(color).opacity(opacity as f32).into(),
                    drawing_path::stroke(width, dash.as_deref(), line),
                    false,
                    window,
                ),
                Shape::Polygon {
                    points,
                    color,
                    fill_rule,
                    opacity,
                } => paint(
                    points,
                    rgb(color).opacity(opacity as f32).into(),
                    drawing_path::filled(fill_rule),
                    true,
                    window,
                ),
                Shape::Rect {
                    area,
                    color,
                    border,
                    opacity,
                } => {
                    let opacity = opacity as f32;
                    let background = color.map_or_else(transparent_black, |color| {
                        rgb(color).opacity(opacity).into()
                    });
                    let quad =
                        fill(area.bounds(bounds.origin), background).corner_radii(area.corners());
                    window.paint_quad(match &border {
                        Some(border) => border.apply(quad, opacity),
                        None => quad,
                    });
                }
                Shape::Gradient { area, ramp } => {
                    area.paint(window, bounds.origin, ramp.background());
                }
                Shape::GradientPolygon {
                    points,
                    fill_rule,
                    ramp,
                } => {
                    let path = drawing_path::filled(fill_rule);
                    paint(points, ramp.background(), path, true, window);
                }
                Shape::Pattern {
                    area,
                    color,
                    stripe,
                    gap,
                    opacity,
                } => {
                    area.paint(
                        window,
                        bounds.origin,
                        pattern_slash(
                            rgb(color).opacity(opacity as f32),
                            stripe as f32,
                            gap as f32,
                        ),
                    );
                }
                Shape::Shadow {
                    area,
                    color,
                    dx,
                    dy,
                    blur,
                    spread,
                    opacity,
                    inset,
                } => {
                    let shadow = BoxShadow::new(
                        px(dx as f32),
                        px(dy as f32),
                        rgb(color).opacity(opacity as f32).into(),
                    )
                    .blur_radius(px(blur as f32))
                    .spread_radius(px(spread as f32));
                    let region = area.bounds(bounds.origin);
                    if inset {
                        window.paint_inset_shadows(region, area.corners(), &[shadow.inset()]);
                    } else {
                        window.paint_drop_shadows(region, area.corners(), &[shadow]);
                    }
                }
                Shape::Circle {
                    x,
                    y,
                    radius,
                    color,
                    opacity,
                } => {
                    let d = px(radius * 2.);
                    let area = Bounds::new(at(x - radius, y - radius), size(d, d));
                    window.paint_quad(quad(
                        area,
                        px(radius),
                        rgb(color).opacity(opacity as f32),
                        px(0.),
                        transparent_black(),
                        Default::default(),
                    ));
                }
                Shape::Line {
                    x,
                    y,
                    x2,
                    y2,
                    width,
                    color,
                    line,
                    opacity,
                } => {
                    let mut path = drawing_path::stroke(width, None, line);
                    path.move_to(at(x, y));
                    path.line_to(at(x2, y2));
                    match path.build() {
                        Ok(path) => window.paint_path(path, rgb(color).opacity(opacity as f32)),
                        Err(err) => eprintln!("GPUI canvas line: {err}"),
                    }
                }
            }
        }
    }
}
