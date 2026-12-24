use super::{Appearance, Node, View, WindowGroup, bridge, canvas_image};
use gpui::{prelude::*, *};
use magnus::prelude::*;
use serde::Deserialize;
use std::{cell::Cell, collections::BTreeMap, num::NonZeroU64, rc::Rc, time::Duration};

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum Playback {
    Once,
    Repeat,
    Synced,
}

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum Preset {
    Linear,
    Quadratic,
    EaseInOut,
    EaseOutQuint,
    Heartbeat,
    Bounce,
    Pulsating,
}

#[derive(Deserialize)]
#[serde(untagged)]
enum Curve {
    Preset(Preset),
    Samples(Vec<f32>),
    Live(FrameHook),
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct TimingSpec {
    duration_ms: u16,
    playback: Playback,
    easing: Curve,
    max_fps: Option<f32>,
    steps: Option<usize>,
}

#[derive(Deserialize)]
#[serde(try_from = "TimingSpec")]
struct Timing(Animation, Option<FrameHook>);

impl TryFrom<TimingSpec> for Timing {
    type Error = &'static str;

    fn try_from(spec: TimingSpec) -> Result<Self, Self::Error> {
        if !(1..=60_000).contains(&spec.duration_ms)
            || spec.steps.is_some_and(|n| !(1..=4096).contains(&n))
            || spec
                .max_fps
                .is_some_and(|fps| !(1.0..=240.0).contains(&fps))
            || (spec.steps.is_some() && spec.max_fps.is_some())
        {
            return Err("invalid animation timing");
        }
        let animation = Animation::new(Duration::from_millis(spec.duration_ms.into()));
        let mut animation = match spec.playback {
            Playback::Once => animation,
            Playback::Repeat => animation.repeat(),
            Playback::Synced => animation.repeat_synced(),
        };
        if let Some(fps) = spec.max_fps {
            animation = animation.with_max_fps(fps);
        }
        if let Some(steps) = spec.steps {
            animation = animation.with_steps(steps);
        }
        let animation = match spec.easing {
            Curve::Live(hook) => return Ok(Self(animation, Some(hook))),
            Curve::Preset(preset) => match preset {
                Preset::Linear => animation,
                Preset::Quadratic => animation.with_easing(quadratic),
                Preset::EaseInOut => animation.with_easing(ease_in_out),
                Preset::EaseOutQuint => animation.with_easing(ease_out_quint()),
                Preset::Heartbeat => animation.with_easing(heartbeat),
                Preset::Bounce => animation.with_easing(bounce(ease_in_out)),
                Preset::Pulsating => animation.with_easing(pulsating_between(0., 1.)),
            },
            Curve::Samples(points) => {
                if !(2..=257).contains(&points.len())
                    || points.iter().any(|n| !(-4.0..=4.0).contains(n))
                {
                    return Err("invalid animation samples");
                }
                animation.with_easing(move |delta| {
                    let scaled = delta.clamp(0., 1.) * (points.len() - 1) as f32;
                    let i = (scaled as usize).min(points.len() - 2);
                    AnimationPhase(scaled - i as f32).interpolate(points[i], points[i + 1])
                })
            }
        };
        Ok(Self(animation, None))
    }
}

// GPUI calls the animator immediately after easing. Its input must always be finite,
// so carry errors separately and report them once a Window and App are available.
type EasingError = Option<Rc<Cell<Option<String>>>>;

impl Timing {
    fn native(
        &self,
        route: u64,
        segment: usize,
        failure: &WindowGroup,
        issue: &mut EasingError,
    ) -> Animation {
        let animation = self.0.clone();
        let Some(hook) = self.1 else {
            return animation;
        };
        let issue = issue.get_or_insert_default().clone();
        let failure = failure.clone();
        animation.with_easing(move |t| {
            if failure.failed() {
                return t;
            }
            hook.easing(route, segment, t).unwrap_or_else(|error| {
                issue.set(Some(error));
                t
            })
        })
    }
}

#[derive(Deserialize, Clone, Copy)]
#[serde(rename_all = "snake_case")]
enum SpringMode {
    Running,
    Paused,
    Stopped,
    Completed,
    Cancelled,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Spring {
    target: f32,
    initial: Option<f32>,
    stiffness: f32,
    damping: f32,
    mass: f32,
    epsilon: f32,
    playback: SpringMode,
}

impl Spring {
    fn native(&self) -> SpringAnimation<AnimationPhase> {
        let config = SpringConfig::new(self.stiffness, self.damping, self.mass);
        let mut spring = SpringAnimation::new(config)
            .to(AnimationPhase(self.target))
            .with_epsilon(self.epsilon)
            .playback(match self.playback {
                SpringMode::Running => SpringPlayback::Running,
                SpringMode::Paused => SpringPlayback::Paused,
                SpringMode::Stopped => SpringPlayback::Stopped,
                SpringMode::Completed => SpringPlayback::Completed,
                SpringMode::Cancelled => SpringPlayback::Cancelled,
            });
        if let Some(initial) = self.initial {
            spring = spring.from(AnimationPhase(initial));
        }
        spring
    }
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
enum Plan {
    Single { animation: Timing },
    Sequence { animations: Vec<Timing> },
    Spring(Spring),
}

// Deterministic order: axis-specific padding and explicit border width override shorthand.
#[derive(Deserialize, Copy, Clone, PartialEq, Eq, PartialOrd, Ord)]
#[serde(rename_all = "snake_case")]
enum Property {
    Left,
    Top,
    Width,
    Height,
    Opacity,
    Radius,
    Padding,
    PaddingX,
    PaddingY,
    Border,
    BorderWidth,
    Background,
    Color,
}

impl Property {
    fn valid(self, value: f64) -> bool {
        if matches!(self, Self::Opacity) {
            return (0.0..=1.0).contains(&value);
        }
        if value.fract() != 0.0 {
            return false;
        }
        match self {
            Self::Left | Self::Top => (-65535.0..=65535.0).contains(&value),
            Self::Border | Self::Background | Self::Color => (0.0..=16777215.0).contains(&value),
            _ => (0.0..=65535.0).contains(&value),
        }
    }

    fn apply(self, el: Div, phase: AnimationPhase, from: f64, to: f64) -> Div {
        let n = phase.interpolate(from as f32, to as f32);
        let size = px(n.clamp(0., 65535.));
        let offset = px(n.clamp(-65535., 65535.));
        let color = || phase.interpolate_clamped(rgb(from as u32), rgb(to as u32));
        match self {
            Self::Left => el.left(offset),
            Self::Top => el.top(offset),
            Self::Width => el.w(size),
            Self::Height => el.h(size),
            Self::Opacity => el.opacity(n.clamp(0., 1.)),
            Self::Radius => el.rounded(size),
            Self::Padding => el.p(size),
            Self::PaddingX => el.px(size),
            Self::PaddingY => el.py(size),
            Self::Border => el.border(px(1.)).border_color(color()),
            Self::BorderWidth => el.border(size),
            Self::Background => el.bg(color()),
            Self::Color => el.text_color(color()),
        }
    }
}

type Frame = BTreeMap<Property, f64>;

#[derive(Clone, Copy, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct FrameHook {
    hook: usize,
    generation: NonZeroU64,
}

impl FrameHook {
    fn args(self, route: u64, segment: usize, progress: f32) -> (u64, usize, u64, usize, f64) {
        (
            route,
            self.hook,
            self.generation.get(),
            segment,
            f64::from(progress),
        )
    }

    pub(crate) fn easing(self, route: u64, segment: usize, progress: f32) -> Result<f32, String> {
        let value: Option<f64> = bridge()?
            .funcall(
                "dispatch_motion_easing",
                self.args(route, segment, progress),
            )
            .map_err(|error| error.to_string())?;
        match value {
            Some(value) if (-4.0..=4.0).contains(&value) => Ok(value as f32),
            Some(_) => Err("invalid live easing result".into()),
            None => Ok(progress), // Retired generation; never call the replacement's closure.
        }
    }

    fn json<T: serde::de::DeserializeOwned>(
        self,
        method: &'static str,
        route: u64,
        segment: usize,
        progress: f32,
    ) -> Result<Option<T>, String> {
        let json: Option<String> = bridge()?
            .funcall(method, self.args(route, segment, progress))
            .map_err(|error| error.to_string())?;
        let Some(json) = json else {
            return Ok(None);
        };
        if json.len() > 65_536 {
            return Err("motion frame exceeds 65536 bytes".into());
        }
        canvas_image::painting(|| serde_json::from_str(&json))
            .map(Some)
            .map_err(|error| error.to_string())
    }
}

type Renderer = dyn Fn(Box<Node>, &mut Window, &mut App) -> AnyElement;

// Render through the owning view so buttons use the same event channel as static children.
#[derive(IntoElement)]
struct LiveChild {
    content: Result<(Box<Node>, Rc<Renderer>), String>,
    failure: WindowGroup,
}

impl RenderOnce for LiveChild {
    fn render(self, window: &mut Window, cx: &mut App) -> impl IntoElement {
        if !self.failure.failed() {
            match self.content {
                Ok((node, render)) => return render(node, window, cx),
                Err(error) => {
                    self.failure.fail(error, cx);
                    window.defer(cx, |window, _| window.remove_window());
                }
            }
        }
        div().into_any_element()
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Spec {
    frames: Vec<Frame>,
    plan: Plan,
    map_element: Option<Appearance>,
    map_frame: Option<FrameHook>,
    render_frame: Option<FrameHook>,
}

#[derive(Deserialize)]
#[serde(try_from = "Spec")]
pub(super) struct Mapped {
    frames: Rc<[Frame]>,
    plan: Plan,
    map_element: Option<Appearance>,
    map_frame: Option<FrameHook>,
    render_frame: Option<FrameHook>,
}

impl TryFrom<Spec> for Mapped {
    type Error = &'static str;

    fn try_from(spec: Spec) -> Result<Self, Self::Error> {
        let frames = &spec.frames;
        if !(2..=33).contains(&frames.len())
            || (frames[0].is_empty() && spec.render_frame.is_none() && spec.map_frame.is_none())
            || (spec.map_element.is_some() && spec.map_frame.is_some())
            || frames.iter().any(|frame| {
                !frame.keys().eq(frames[0].keys())
                    || frame
                        .iter()
                        .any(|(property, value)| !property.valid(*value))
            })
        {
            return Err("invalid motion keyframes");
        }
        let count = frames.len() - 1;
        let valid = match &spec.plan {
            Plan::Single { .. } => count == 1,
            Plan::Sequence { animations } => {
                animations.len() == count
                    && animations
                        .iter()
                        .take(count - 1)
                        .all(|timing| timing.0.oneshot)
            }
            Plan::Spring(spring) => {
                let range = 0.0..=count as f32;
                range.contains(&spring.target)
                    && spring
                        .initial
                        .is_none_or(|initial| range.contains(&initial))
                    && (1.0..=2000.0).contains(&spring.stiffness)
                    && (0.1..=100.0).contains(&spring.damping)
                    && (0.1..=10.0).contains(&spring.mass)
                    && (0.0001..=0.25).contains(&spring.epsilon)
            }
        };
        if !valid {
            return Err("invalid motion sequence or spring");
        }
        Ok(Self {
            frames: spec.frames.into(),
            plan: spec.plan,
            map_element: spec.map_element,
            map_frame: spec.map_frame,
            render_frame: spec.render_frame,
        })
    }
}

fn interpolate(mut el: Div, frames: &[Frame], i: usize, phase: AnimationPhase) -> Div {
    // Deserialization has verified identical property sets in this sorted pair.
    for ((property, from), to) in frames[i].iter().zip(frames[i + 1].values()) {
        el = property.apply(el, phase, *from, *to);
    }
    el
}

impl Mapped {
    pub(super) fn element(
        &self,
        key: &str,
        child: AnyElement,
        route: u64,
        failure: &WindowGroup,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let el = div().child(child);
        let frames = self.frames.clone();
        let count = frames.len();
        let live = self.render_frame.map(|hook| {
            let failure = failure.clone();
            let render: Rc<Renderer> =
                Rc::new(cx.processor(move |_, node: Box<Node>, window, cx| {
                    node.element(route, &failure, window, cx)
                }));
            (hook, render)
        });
        let mapper = self.map_frame;
        let group = failure.clone();
        let apply = move |el: Div, segment: usize, progress: f32, issue: &EasingError| {
            let fail = |message| {
                div().child(LiveChild {
                    content: Err(message),
                    failure: group.clone(),
                })
            };
            if let Some(error) = issue.as_ref().and_then(|cell| cell.take()) {
                return fail(error);
            }
            let mut el = interpolate(el, &frames, segment, AnimationPhase(progress));
            if (mapper.is_some() || live.is_some()) && group.failed() {
                return el;
            }
            if let Some(hook) = mapper {
                match hook.json::<Appearance>("dispatch_motion_map", route, segment, progress) {
                    Ok(Some(style)) => el = style.apply(el),
                    Ok(None) => return el,
                    Err(error) => return fail(error),
                }
            }
            if let Some((hook, render)) = &live {
                match hook.json("dispatch_motion_frame", route, segment, progress) {
                    Ok(Some(node)) => {
                        el = el.child(LiveChild {
                            content: Ok((node, render.clone())),
                            failure: group.clone(),
                        })
                    }
                    Ok(None) => {}
                    Err(error) => return fail(error),
                }
            }
            el
        };
        let style = |el: Div| match &self.map_element {
            Some(style) => style.apply(el),
            None => el,
        };
        let mut issue = None;
        match &self.plan {
            Plan::Single { animation } => el
                .with_animation(
                    SharedString::from(format!("single:{key}")),
                    animation.native(route, 0, failure, &mut issue),
                    move |el, d| apply(el, 0, d, &issue),
                )
                .map_element(style)
                .into_any_element(),
            Plan::Sequence { animations } => el
                .with_animations(
                    SharedString::from(format!("chain:{key}:{count}")),
                    animations
                        .iter()
                        .enumerate()
                        .map(|(i, timing)| timing.native(route, i, failure, &mut issue))
                        .collect(),
                    move |el, i, d| apply(el, i, d, &issue),
                )
                .map_element(style)
                .into_any_element(),
            Plan::Spring(spring) => el
                .with_spring(
                    SharedString::from(format!("motion-spring:{key}")),
                    spring.native(),
                    move |el, phase| {
                        // A spring can overshoot either edge; carry the displacement into the edge segment.
                        let i = (phase.0 as usize).min(count - 2);
                        apply(el, i, phase.0 - i as f32, &None)
                    },
                )
                .map_element(style)
                .into_any_element(),
        }
    }
}
