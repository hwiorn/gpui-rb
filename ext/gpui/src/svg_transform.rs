use super::{WindowGroup, transition::FrameHook};
use gpui::{
    Animation, AnimationExt, AnyElement, App, Easing, IntoElement, RenderOnce, Svg,
    TimedTransformation, Transformation, Window, div, ease_in_out, ease_out_quint, heartbeat,
    point, px, quadratic, radians, size,
};
use serde::Deserialize;
use std::{num::NonZeroU64, time::Duration};

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Preset {
    Linear,
    Quadratic,
    EaseInOut,
    EaseOutQuint,
    Heartbeat,
}

impl From<Preset> for Easing {
    fn from(curve: Preset) -> Self {
        match curve {
            Preset::Linear => Self::Linear,
            Preset::Quadratic => Self::Quadratic,
            Preset::EaseInOut => Self::EaseInOut,
            Preset::EaseOutQuint => Self::EaseOutQuint,
            Preset::Heartbeat => Self::Heartbeat,
        }
    }
}

#[derive(Clone, Copy, Deserialize)]
#[serde(untagged)]
enum Curve {
    Native(Preset),
    Live(FrameHook),
}

impl Curve {
    fn sample(self, route: u64, t: f32) -> Result<f32, String> {
        match self {
            Self::Live(hook) => hook.easing(route, 0, t),
            Self::Native(curve) => Ok(match curve {
                Preset::Linear => t,
                Preset::Quadratic => quadratic(t),
                Preset::EaseInOut => ease_in_out(t),
                Preset::EaseOutQuint => ease_out_quint()(t),
                Preset::Heartbeat => heartbeat(t),
            }),
        }
    }
}

#[derive(Clone, Copy, Deserialize)]
#[serde(deny_unknown_fields)]
struct Pose {
    scale: [f32; 2],
    translate: [f32; 2],
    alpha: f32,
    rotation: f32,
}

impl Pose {
    fn valid(&self) -> bool {
        self.scale.iter().all(|n| (0.01..=64.).contains(n))
            && self
                .translate
                .iter()
                .all(|n| (-65535.0..=65535.).contains(n))
            && (0.0..=1.).contains(&self.alpha)
            && (-360.0..=360.0).contains(&self.rotation)
    }

    fn transform(&self) -> Transformation {
        Transformation::alpha(self.alpha)
            .with_scaling(size(self.scale[0], self.scale[1]))
            .with_translation(point(px(self.translate[0]), px(self.translate[1])))
            .with_rotation(radians(self.rotation.to_radians()))
    }
}

#[derive(Clone, Copy, Deserialize)]
#[serde(deny_unknown_fields)]
struct Wire {
    live_id: Option<NonZeroU64>,
    scale: [f32; 2],
    translate: [f32; 2],
    alpha: f32,
    duration_ms: Option<u16>,
    from: Option<Pose>,
    spin: Option<bool>,
    alternate: Option<bool>,
    max_fps: Option<u8>,
    easing: Option<Curve>,
    alpha_easing: Option<Curve>,
    translation_easing: Option<Curve>,
    scale_easing: Option<Curve>,
    rotation_easing: Option<Curve>,
}

#[derive(Deserialize)]
#[serde(try_from = "Wire")]
pub(super) struct Transform(Wire);

impl TryFrom<Wire> for Transform {
    type Error = &'static str;
    fn try_from(input: Wire) -> Result<Self, Self::Error> {
        let end = Pose {
            scale: input.scale,
            translate: input.translate,
            alpha: input.alpha,
            rotation: 0.,
        };
        let timed = input.from.is_some()
            || input.spin.is_some()
            || input.alternate.is_some()
            || input.max_fps.is_some()
            || input.easing.is_some()
            || input.alpha_easing.is_some()
            || input.scale_easing.is_some()
            || input.translation_easing.is_some()
            || input.rotation_easing.is_some();
        let live = [
            input.easing,
            input.alpha_easing,
            input.translation_easing,
            input.scale_easing,
            input.rotation_easing,
        ]
        .into_iter()
        .any(|curve| matches!(curve, Some(Curve::Live(_))));
        if live != input.live_id.is_some()
            || !end.valid()
            || input.from.as_ref().is_some_and(|p| !p.valid())
            || input.duration_ms.is_some_and(|n| !(1..=60000).contains(&n))
            || input.max_fps.is_some_and(|n| !(1..=240).contains(&n))
            || (timed && input.duration_ms.is_none())
            || (input.spin == Some(true)
                && (input.scale != [1., 1.] || input.translate != [0., 0.] || input.alpha != 1.))
        {
            return Err("invalid SVG transformation");
        }
        Ok(Self(input))
    }
}

impl Transform {
    pub(super) fn apply(
        &self,
        svg: Svg,
        degrees: f32,
        route: u64,
        failure: &WindowGroup,
        cx: &App,
    ) -> AnyElement {
        let props = &self.0;
        // Built-in timings stay on GPUI's sprite renderer. Only callable
        // channels need layout-time progress and a guarded Ruby dispatch.
        if let (Some(id), Some(ms)) = (props.live_id, props.duration_ms) {
            if cx.reduce_motion() {
                return svg
                    .with_transformation(
                        props.from.as_ref().map(Pose::transform).unwrap_or_default(),
                    )
                    .into_any_element();
            }
            let mut animation = Animation::new(Duration::from_millis(ms.into())).repeat();
            if let Some(fps) = props.max_fps {
                animation = animation.with_max_fps(fps.into());
            }
            return AnimatedSvg {
                svg,
                props: *props,
                route,
                degrees,
                progress: 0.,
                failure: failure.clone(),
            }
            .with_animation(("ruby-svg", id.get()), animation, |icon, progress| {
                AnimatedSvg { progress, ..icon }
            })
            .into_any_element();
        }
        let end = Transformation::scale(size(props.scale[0], props.scale[1]))
            .with_translation(point(px(props.translate[0]), px(props.translate[1])))
            .with_rotation(radians(degrees.to_radians()))
            .with_alpha(props.alpha);
        let Some(ms) = props.duration_ms else {
            return svg.with_transformation(end).into_any_element();
        };
        let period = Duration::from_millis(ms.into());
        let start = props.from.as_ref().map(Pose::transform).unwrap_or_default();
        let mut timed = if props.spin.unwrap_or(false) {
            TimedTransformation::rotation(period, start)
        } else {
            TimedTransformation::new(period).from(start).to(end)
        };
        if let Some(Curve::Native(curve)) = props.easing {
            timed = timed.with_easing(curve.into());
        }
        if let Some(Curve::Native(curve)) = props.scale_easing {
            timed = timed.with_scale_easing(curve.into());
        }
        if let Some(Curve::Native(curve)) = props.translation_easing {
            timed = timed.with_translation_easing(curve.into());
        }
        if let Some(Curve::Native(curve)) = props.rotation_easing {
            timed = timed.with_rotation_easing(curve.into());
        }
        if let Some(Curve::Native(curve)) = props.alpha_easing {
            timed = timed.with_alpha_easing(curve.into());
        }
        if let Some(fps) = props.max_fps {
            timed = timed.with_max_fps(fps.into());
        }
        if props.alternate.unwrap_or(true) {
            timed = timed.alternate();
        }
        svg.with_timed_transformation(timed).into_any_element()
    }
}

#[derive(IntoElement)]
struct AnimatedSvg {
    svg: Svg,
    props: Wire,
    route: u64,
    degrees: f32,
    progress: f32,
    failure: WindowGroup,
}

impl AnimatedSvg {
    fn sample(&self) -> Result<Transformation, String> {
        let p = self.props;
        let t = if p.alternate.unwrap_or(true) {
            1. - (2. * self.progress - 1.).abs()
        } else {
            self.progress
        };
        let from = p.from.unwrap_or(Pose {
            scale: [1., 1.],
            translate: [0., 0.],
            alpha: 1.,
            rotation: 0.,
        });
        let to = if p.spin == Some(true) {
            Pose {
                rotation: from.rotation + 360.,
                ..from
            }
        } else {
            Pose {
                scale: p.scale,
                translate: p.translate,
                alpha: p.alpha,
                rotation: self.degrees,
            }
        };

        let default = if [
            p.scale_easing,
            p.translation_easing,
            p.rotation_easing,
            p.alpha_easing,
        ]
        .iter()
        .any(Option::is_none)
        {
            p.easing
                .map(|curve| curve.sample(self.route, t))
                .transpose()?
                .unwrap_or(t)
        } else {
            t
        };
        let sample =
            |curve: Option<Curve>| curve.map_or(Ok(default), |curve| curve.sample(self.route, t));
        let scale = sample(p.scale_easing)?;
        let move_by = sample(p.translation_easing)?;
        let rotation = sample(p.rotation_easing)?;
        let alpha = sample(p.alpha_easing)?;
        let mix = |a: f32, b: f32, progress: f32| a + (b - a) * progress;
        Ok(Pose {
            scale: [0, 1].map(|i| mix(from.scale[i], to.scale[i], scale).clamp(0.01, 64.)),
            translate: [0, 1]
                .map(|i| mix(from.translate[i], to.translate[i], move_by).clamp(-65535., 65535.)),
            rotation: mix(from.rotation, to.rotation, rotation),
            alpha: mix(from.alpha, to.alpha, alpha).clamp(0., 1.),
        }
        .transform())
    }
}

impl RenderOnce for AnimatedSvg {
    fn render(self, window: &mut Window, cx: &mut App) -> impl IntoElement {
        if !self.failure.failed() {
            match self.sample() {
                Ok(pose) => return self.svg.with_transformation(pose).into_any_element(),
                Err(error) => {
                    self.failure.fail(error, cx);
                    window.defer(cx, |window, _| window.remove_window());
                }
            }
        }
        div().into_any_element()
    }
}
