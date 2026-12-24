use super::*;
use std::{rc::Rc, time::Duration};

#[derive(Deserialize)]
pub(super) struct Options {
    tooltip: Option<Hint>,
    hover_mode: Option<Mode>,
    group_active: Option<(String, u32)>,
    in_focus: Option<u32>,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Mode {
    Modality,
    Independent,
}

#[derive(Clone, Deserialize)]
#[serde(untagged)]
pub(super) enum Hint {
    Text(String),
    Custom(Custom),
}

#[derive(Clone, Deserialize)]
#[serde(try_from = "Spec")]
pub(super) struct Custom(Rc<Spec>);

impl TryFrom<Spec> for Custom {
    type Error = &'static str;

    fn try_from(value: Spec) -> Result<Self, Self::Error> {
        if value.delay_ms.is_some_and(|delay| delay > 60_000)
            || value.description.len() > 4096
            || value.description.trim().is_empty()
            || value.description.chars().any(char::is_control)
        {
            return Err("invalid tooltip description or delay");
        }
        if !matches!(value.child.as_ref(), Node::Column { children, .. } if !children.is_empty()) {
            return Err("expected a nonempty tooltip column");
        }
        let mut remaining = 4096;
        if !value.hoverable && !passive(&value.child, 0, &mut remaining) {
            return Err("invalid passive tooltip content");
        }
        Ok(Self(Rc::new(value)))
    }
}

#[derive(Deserialize)]
struct Spec {
    description: String,
    delay_ms: Option<u16>,
    hoverable: bool,
    child: Box<Node>,
}

fn passive(node: &Node, depth: usize, remaining: &mut usize) -> bool {
    if depth >= 32 || *remaining == 0 {
        return false;
    }
    *remaining -= 1;
    match node {
        Node::Column { children, .. }
        | Node::Row { children, .. }
        | Node::Grid { children, .. }
        | Node::Center { children, .. } => {
            !children.is_empty()
                && children
                    .iter()
                    .all(|child| passive(child, depth + 1, remaining))
        }
        Node::Image(image) => image.passive_tooltip(|child| passive(child, depth + 1, remaining)),
        Node::Text { .. }
        | Node::RichText(_)
        | Node::Canvas(_)
        | Node::Svg { .. }
        | Node::Surface(_)
        | Node::CachedImage(_) => true,
        _ => false,
    }
}

// Simpler passive subset shared by drag previews and overlays.
#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
pub(super) enum Content {
    Column(Box<Stack>),
    Row(Box<Stack>),
    Canvas(drawing::Drawing),
    Text {
        style: Appearance,
        content: String,
        size: f32,
        weight: weight::Weight,
    },
}

#[derive(Deserialize)]
pub(super) struct Stack {
    style: Appearance,
    gap: f32,
    #[serde(deserialize_with = "nonempty")]
    children: Vec<Content>,
}

fn nonempty<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Vec<Content>, D::Error> {
    let items = Vec::<Content>::deserialize(d)?;
    if items.is_empty() {
        return Err(serde::de::Error::custom("empty tooltip layout"));
    }
    Ok(items)
}

impl Content {
    pub(super) fn element(&self) -> AnyElement {
        match self {
            Self::Column(stack) | Self::Row(stack) => {
                let layout = stack.style.apply_layout(div().flex().gap(px(stack.gap)));
                let layout = if matches!(self, Self::Row(_)) {
                    layout.flex_row()
                } else {
                    layout.flex_col()
                };
                stack
                    .style
                    .details
                    .direct(layout)
                    .children(stack.children.iter().map(Self::element))
                    .into_any_element()
            }
            Self::Canvas(canvas) => canvas.element(),
            Self::Text {
                style,
                content,
                size,
                weight,
            } => style
                .apply(div())
                .text_size(px(*size))
                .when_some(weight.label(), |d, weight| d.font_weight(weight))
                .child(content.clone())
                .into_any_element(),
        }
    }
}

struct TipView {
    owner: WeakEntity<View>,
    content: std::rc::Weak<Spec>,
}

impl Render for TipView {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let Some(spec) = self.content.upgrade() else {
            return div();
        };
        let Some(owner) = self.owner.upgrade() else {
            return div();
        };
        let child = owner.update(cx, |view, cx| {
            spec.child.element(view.route, &view.failure, window, cx)
        });
        div()
            .rounded(px(4.))
            .bg(rgb(0x202124))
            .text_color(white())
            // Drawn outside the root that sets the default size.
            .text_size(px(14.))
            .child(child)
    }
}

impl Hint {
    pub(super) fn needs_surface(&self) -> bool {
        matches!(self, Self::Custom(Custom(spec)) if spec.hoverable || spec.delay_ms.is_some())
    }

    pub(super) fn build(&self, owner: &WeakEntity<View>, cx: &mut App) -> AnyView {
        match self {
            Self::Text(text) => cx.new(|_| ButtonHint(text.clone())).into(),
            Self::Custom(Custom(spec)) => cx
                .new(|_| TipView {
                    owner: owner.clone(),
                    content: Rc::downgrade(spec),
                })
                .into(),
        }
    }

    pub(super) fn install(&self, button: Stateful<Div>, owner: WeakEntity<View>) -> Stateful<Div> {
        let (description, delay, hoverable) = match self {
            Self::Text(text) => (text.clone(), None, false),
            Self::Custom(Custom(spec)) => (spec.description.clone(), spec.delay_ms, spec.hoverable),
        };
        let button = button
            .aria_description(description)
            .when_some(delay, |b, delay| {
                b.tooltip_show_delay(Duration::from_millis(delay.into()))
            });
        let hint = self.clone();
        let build = move |_: &mut Window, cx: &mut App| hint.build(&owner, cx);
        if hoverable {
            button.hoverable_tooltip(build)
        } else {
            button.tooltip(build)
        }
    }
}

impl Options {
    pub(super) fn install(&self, button: Stateful<Div>, cx: &Context<View>) -> Stateful<Div> {
        button.when_some(self.tooltip.as_ref(), |b, hint| {
            hint.install(b, cx.entity().downgrade())
        })
    }

    pub(super) fn interactive(&self, button: Stateful<Div>) -> Stateful<Div> {
        button
            .when_some(self.hover_mode.as_ref(), |b, mode| {
                b.hover_listener_mode(match mode {
                    Mode::Independent => HoverListenerMode::InputModalityIndependent,
                    Mode::Modality => HoverListenerMode::InputModalityAware,
                })
            })
            .when_some(self.in_focus, |b, color| b.in_focus(|s| s.bg(rgb(color))))
            .when_some(self.group_active.as_ref(), |b, (group, color)| {
                b.group_active(group.clone(), |s| s.bg(rgb(*color)))
            })
    }
}
