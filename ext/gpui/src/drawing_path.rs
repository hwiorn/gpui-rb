use super::*;

#[derive(Clone, Copy, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
enum Command {
    MoveTo {
        x: f64,
        y: f64,
    },
    LineTo {
        x: f64,
        y: f64,
    },
    CurveTo {
        x: f64,
        y: f64,
        cx: f64,
        cy: f64,
    },
    CubicBezierTo {
        x: f64,
        y: f64,
        cx1: f64,
        cy1: f64,
        cx2: f64,
        cy2: f64,
    },
    ArcTo {
        x: f64,
        y: f64,
        rx: f64,
        ry: f64,
        rotation: f64,
        large_arc: bool,
        sweep: bool,
    },
    Close,
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Outline {
    commands: Vec<Command>,
    fill: Option<u32>,
    gradient: Option<Ramp>,
    stroke: Option<u32>,
    width: Option<f64>,
    dash: Option<Vec<f64>>,
    line: Option<Line>,
    fill_rule: Option<Rule>,
    #[serde(default = "opaque")]
    opacity: f64,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Cap {
    Butt,
    Square,
    Round,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Join {
    Miter,
    Round,
    Bevel,
}

/// The shape of a stroke's ends and corners. GPUI's defaults fill the gaps.
#[derive(Clone, Copy, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Line {
    cap: Option<Cap>,
    join: Option<Join>,
    #[serde(default, deserialize_with = "read_limit")]
    miter_limit: Option<f64>,
}

fn read_limit<'de, D: serde::Deserializer<'de>>(input: D) -> Result<Option<f64>, D::Error> {
    let limit = f64::deserialize(input)?;
    if (1.0..=100.).contains(&limit) {
        Ok(Some(limit))
    } else {
        Err(serde::de::Error::custom("invalid miter limit"))
    }
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum Rule {
    EvenOdd,
    NonZero,
}

pub(super) fn filled(rule: Option<Rule>) -> PathBuilder {
    let fill_rule = match rule {
        None | Some(Rule::EvenOdd) => FillRule::EvenOdd,
        Some(Rule::NonZero) => FillRule::NonZero,
    };
    PathBuilder::fill().with_style(PathStyle::Fill(FillOptions { fill_rule }))
}

pub(super) fn valid_dash(dash: &[f64]) -> bool {
    (1..=64).contains(&dash.len()) && dash.iter().all(|n| (0.25..=65535.).contains(n))
}

pub(super) fn stroke(width: f32, dash: Option<&[f64]>, line: Option<Line>) -> PathBuilder {
    let mut options = StrokeOptions {
        line_width: width,
        ..Default::default()
    };
    if let Some(line) = line {
        match line.cap {
            None | Some(Cap::Butt) => {}
            Some(Cap::Square) => options.line_cap = LineCap::Square,
            Some(Cap::Round) => options.line_cap = LineCap::Round,
        }
        match line.join {
            None | Some(Join::Miter) => {}
            Some(Join::Round) => options.line_join = LineJoin::Round,
            Some(Join::Bevel) => options.line_join = LineJoin::Bevel,
        }
        if let Some(limit) = line.miter_limit {
            options.miter_limit = limit as f32;
        }
    }
    let path = PathBuilder::stroke(px(width)).with_style(PathStyle::Stroke(options));
    match dash {
        Some(values) => path.dash_array(&values.iter().map(|&n| px(n as f32)).collect::<Vec<_>>()),
        None => path,
    }
}

impl Outline {
    pub(super) fn valid(&self) -> bool {
        if !(2..=4096).contains(&self.commands.len())
            || !(0.0..=1.).contains(&self.opacity)
            || self.fill.is_some_and(|c| c > 0xffffff)
            || self.stroke.is_some_and(|c| c > 0xffffff)
            || self.dash.as_deref().is_some_and(|d| !valid_dash(d))
            || (self.line.is_some() && self.stroke.is_none())
            || self
                .width
                .is_some_and(|w| !(w > 0. && w <= MAX_COORD && w as f32 > 0.))
            || self.width.is_some() != self.stroke.is_some()
            || (self.stroke.is_none() && self.dash.is_some())
        {
            return false;
        }
        if let Some(ramp) = &self.gradient {
            if !ramp.valid() || self.fill.is_some() || self.stroke.is_some() || self.opacity != 1. {
                return false;
            }
        } else if self.fill.is_none() && self.stroke.is_none() {
            return false;
        }

        let point_ok = |x: f64, y: f64| x.abs() <= MAX_COORD && y.abs() <= MAX_COORD;
        let mut open = false;
        let mut needs_segment = false;
        for &cmd in &self.commands {
            let valid = match cmd {
                Command::MoveTo { x, y } => {
                    if needs_segment {
                        return false;
                    }
                    open = true;
                    needs_segment = true;
                    point_ok(x, y)
                }
                _ if !open => false,
                Command::Close => {
                    open = false;
                    !needs_segment
                }
                Command::LineTo { x, y } => point_ok(x, y),
                Command::CurveTo { x, y, cx, cy } => point_ok(x, y) && point_ok(cx, cy),
                Command::CubicBezierTo {
                    x,
                    y,
                    cx1,
                    cy1,
                    cx2,
                    cy2,
                } => point_ok(x, y) && point_ok(cx1, cy1) && point_ok(cx2, cy2),
                Command::ArcTo {
                    x,
                    y,
                    rx,
                    ry,
                    rotation,
                    ..
                } => {
                    point_ok(x, y)
                        && (0.01..=MAX_COORD).contains(&rx)
                        && (0.01..=MAX_COORD).contains(&ry)
                        && rotation.abs() <= 360.
                }
            };
            if !valid {
                return false;
            }
            if !matches!(cmd, Command::MoveTo { .. }) {
                needs_segment = false;
            }
        }
        !needs_segment
    }

    pub(super) fn paint(self, origin: Point<Pixels>, window: &mut Window) {
        let at = |x: f64, y: f64| origin + point(px(x as f32), px(y as f32));
        let color = |c| rgb(c).opacity(self.opacity as f32);
        let mut render = |mut builder: PathBuilder, background: Background| {
            for &cmd in &self.commands {
                match cmd {
                    Command::MoveTo { x, y } => builder.move_to(at(x, y)),
                    Command::LineTo { x, y } => builder.line_to(at(x, y)),
                    Command::CurveTo { x, y, cx, cy } => builder.curve_to(at(x, y), at(cx, cy)),
                    Command::CubicBezierTo {
                        x,
                        y,
                        cx1,
                        cy1,
                        cx2,
                        cy2,
                    } => builder.cubic_bezier_to(at(x, y), at(cx1, cy1), at(cx2, cy2)),
                    Command::ArcTo {
                        x,
                        y,
                        rx,
                        ry,
                        rotation,
                        large_arc,
                        sweep,
                    } => builder.arc_to(
                        point(px(rx as f32), px(ry as f32)),
                        px(rotation as f32),
                        large_arc,
                        sweep,
                        at(x, y),
                    ),
                    Command::Close => builder.close(),
                }
            }
            match builder.build() {
                Ok(path) => window.paint_path(path, background),
                Err(error) => eprintln!("GPUI canvas path: {error}"),
            }
        };
        if let Some(ramp) = self.gradient {
            render(filled(self.fill_rule), ramp.background());
        } else if let Some(fill) = self.fill {
            render(filled(self.fill_rule), color(fill).into());
        }
        if let (Some(line), Some(width)) = (self.stroke, self.width) {
            render(
                stroke(width as f32, self.dash.as_deref(), self.line),
                color(line).into(),
            );
        }
    }
}
