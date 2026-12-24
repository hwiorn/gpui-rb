use super::*;

#[path = "motion.rs"]
mod motion;
pub(super) use motion::FrameHook;

#[derive(Deserialize, Clone, Copy)]
#[serde(rename_all = "lowercase")]
enum Property {
    Left,
    Width,
    Phase,
}

#[derive(Deserialize, Default, Clone, Copy)]
#[serde(rename_all = "snake_case")]
enum OpacityEasing {
    #[default]
    Linear,
    EaseInOut,
}

#[derive(Deserialize)]
#[serde(tag = "effect", rename_all = "snake_case")]
enum Effect {
    Mapped(motion::Mapped),
    Spring {
        property: Property,
        target: f32,
        damping: f32,
        #[serde(default)]
        stops: Vec<(f32, u32)>,
    },
    OpacitySequence {
        values: Vec<f32>,
        duration_ms: u16,
        #[serde(default)]
        repeat: bool,
        #[serde(default)]
        easing: OpacityEasing,
    },
}

#[derive(Deserialize)]
struct Wire {
    key: String,
    child: Box<Node>,
    #[serde(flatten)]
    effect: Effect,
}

#[derive(Deserialize)]
#[serde(try_from = "Wire")]
pub(super) struct Transition(Wire);

impl TryFrom<Wire> for Transition {
    type Error = &'static str;
    fn try_from(wire: Wire) -> Result<Self, Self::Error> {
        let valid = match &wire.effect {
            Effect::Mapped(_) => true,
            Effect::Spring {
                property,
                target,
                damping,
                stops,
            } => {
                (1.0..=64.0).contains(damping)
                    && match property {
                        Property::Left => stops.is_empty() && target.abs() <= 65535.,
                        Property::Width => stops.is_empty() && (0.0..=65535.).contains(target),
                        Property::Phase => {
                            (2..=33).contains(&stops.len())
                                && (0.0..=(stops.len() - 1) as f32).contains(target)
                                && stops.iter().all(|(width, color)| {
                                    (0.0..=65535.).contains(width) && *color <= 0xffffff
                                })
                        }
                    }
            }
            Effect::OpacitySequence {
                values,
                duration_ms,
                ..
            } => {
                (2..=33).contains(&values.len())
                    && (1..=60000).contains(duration_ms)
                    && values.iter().all(|n| (0.0..=1.0).contains(n))
            }
        };
        if !valid
            || !(1..=64).contains(&wire.key.len())
            || !wire
                .key
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"_.-".contains(&c))
        {
            return Err("invalid transition");
        }
        Ok(Self(wire))
    }
}

impl Transition {
    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let child = self.0.child.element(route, failure, window, cx);
        match &self.0.effect {
            Effect::Mapped(mapped) => mapped.element(&self.0.key, child, route, failure, cx),
            Effect::Spring {
                property: Property::Phase,
                target,
                damping,
                stops,
            } => {
                let id = SharedString::from(format!("phase:{}", self.0.key));
                let animation = SpringAnimation::new(SpringConfig::new(170., *damping, 1.))
                    .to(AnimationPhase(*target))
                    .with_epsilon(0.001);
                let stops = stops.clone();
                div()
                    .child(child)
                    .with_spring(id, animation, move |el, phase| {
                        // Edge segments carry overshoot in width, never in a color channel.
                        let i = (phase.0 as usize).min(stops.len() - 2);
                        let (a, b) = (stops[i], stops[i + 1]);
                        let local = AnimationPhase(phase.0 - i as f32);
                        let width = local.interpolate(a.0, b.0).clamp(0., 65535.);
                        let color = local.interpolate_clamped(rgb(a.1), rgb(b.1));
                        el.w(px(width)).bg(color)
                    })
                    .into_any_element()
            }
            Effect::Spring {
                property,
                target,
                damping,
                ..
            } => {
                let width = matches!(property, Property::Width);
                let animation = SpringAnimation::new(SpringConfig::new(170., *damping, 1.))
                    .to(px(*target))
                    .with_epsilon(0.25);
                let id = SharedString::from(format!("spring:{}", self.0.key));
                div()
                    .child(child)
                    .with_spring(id, animation, move |el, value| {
                        if width {
                            el.w(value.max(px(0.)))
                        } else {
                            el.left(value)
                        }
                    })
                    .into_any_element()
            }
            Effect::OpacitySequence {
                values,
                duration_ms,
                repeat,
                easing,
            } => {
                let frames = values.clone();
                let (repeat, easing) = (*repeat, *easing);
                let segments = frames.len() - 1;
                let id = SharedString::from(format!(
                    "opacity:{}:{segments}:{duration_ms}:{repeat}",
                    self.0.key
                ));
                let duration = std::time::Duration::from_millis((*duration_ms).into());
                let steps = if repeat {
                    // Repeating each step would leave GPUI on the first step forever.
                    vec![Animation::new(duration * segments as u32).repeat()]
                } else {
                    vec![Animation::new(duration); segments]
                };
                div()
                    .child(child)
                    .with_animations(id, steps, move |el, i, delta| {
                        let (i, delta) = if repeat {
                            let phase = delta * segments as f32;
                            let segment = (phase as usize).min(segments - 1);
                            (segment, phase - segment as f32)
                        } else {
                            (i, delta)
                        };
                        let delta = match easing {
                            OpacityEasing::Linear => delta,
                            OpacityEasing::EaseInOut => ease_in_out(delta),
                        };
                        el.opacity(frames[i] + (frames[i + 1] - frames[i]) * delta)
                    })
                    .into_any_element()
            }
        }
    }
}
