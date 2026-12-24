use gpui::{prelude::*, *};
use serde::Deserialize;
use std::time::Duration;

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Motion {
    Rotate,
    Pulse,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Mode {
    Retained,
    Rerender,
}

#[derive(Deserialize, Clone, Copy, Default)]
#[serde(rename_all = "snake_case")]
enum Curve {
    #[default]
    #[serde(skip)]
    ByMotion,
    Linear,
    EaseInOut,
    EaseOutQuint,
    Bounce,
}

impl Curve {
    // The first value is for the retained renderer, the function is for a redrawn SVG.
    fn profile(self, pulse: bool) -> (Easing, fn(f32) -> f32) {
        match self {
            Self::ByMotion if pulse => (Easing::EaseOutQuint, |t| ease_out_quint()(t)),
            Self::ByMotion | Self::Linear => (Easing::Linear, linear),
            Self::EaseInOut => (Easing::EaseInOut, ease_in_out),
            Self::EaseOutQuint => (Easing::EaseOutQuint, |t| ease_out_quint()(t)),
            Self::Bounce => (Easing::EaseInOut, |t| bounce(ease_in_out)(t)),
        }
    }
}

#[derive(Deserialize)]
#[serde(try_from = "Spec")]
pub(super) struct Sprite(Spec);

#[derive(Deserialize)]
struct Spec {
    id: usize,
    source: String,
    size: u16,
    color: u32,
    period_ms: u16,
    mode: Mode,
    motion: Motion,
    #[serde(default)]
    easing: Curve,
    max_fps: Option<u8>,
}

impl TryFrom<Spec> for Sprite {
    type Error = &'static str;
    fn try_from(s: Spec) -> Result<Self, Self::Error> {
        if !(1..=262144).contains(&s.source.len())
            || !(1..=512).contains(&s.size)
            || s.color > 0xffffff
            || !(1..=60000).contains(&s.period_ms)
            || s.max_fps.is_some_and(|n| !(1..=240).contains(&n))
        {
            return Err("invalid SVG sprite");
        }
        Ok(Self(s))
    }
}

impl Sprite {
    pub(super) fn element(&self) -> AnyElement {
        let spec = &self.0;
        let period = Duration::from_millis(spec.period_ms.into());
        let pulse = matches!(spec.motion, Motion::Pulse);
        let alternate = matches!(spec.easing, Curve::Bounce);
        let (retained, sample) = spec.easing.profile(pulse);
        let mark = svg()
            .data(spec.source.as_bytes())
            .size(px(spec.size.into()))
            .text_color(rgb(spec.color));
        match spec.mode {
            Mode::Retained => {
                let mut timed = match spec.motion {
                    Motion::Rotate => {
                        TimedTransformation::rotation(period, Transformation::default())
                            .with_rotation_easing(retained)
                    }
                    Motion::Pulse => TimedTransformation::new(period)
                        .from(Transformation::alpha(0.6))
                        .to(Transformation::scale(size(1.5, 1.5)).with_alpha(0.))
                        .with_scale_easing(retained),
                };
                if alternate {
                    timed = timed.alternate();
                }
                if let Some(fps) = spec.max_fps {
                    timed = timed.with_max_fps(fps.into());
                }
                mark.with_timed_transformation(timed).into_any_element()
            }
            Mode::Rerender => {
                let mut animation = Animation::new(period).repeat_synced();
                if let Some(fps) = spec.max_fps {
                    animation = animation.with_max_fps(fps.into());
                }
                mark.with_animation(("svg-sprite", spec.id), animation, move |mark, delta| {
                    let progress = sample(delta);
                    let transform = if pulse {
                        let k = 1. + 0.5 * progress;
                        let alpha = if alternate {
                            bounce(linear)(delta)
                        } else {
                            delta
                        };
                        Transformation::scale(size(k, k)).with_alpha(0.6 * (1. - alpha))
                    } else {
                        Transformation::rotate(radians(progress * std::f32::consts::TAU))
                    };
                    mark.with_transformation(transform)
                })
                .into_any_element()
            }
        }
    }
}
