use super::*;
use drawing_hooks::{Hook, geometry};
use serde_json::{Value, json};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Definition {
    id: usize,
    hook: usize,
    generation: u64,
    style: Appearance,
}

impl Definition {
    pub(super) fn element(&self, route: u64, failure: &WindowGroup) -> AnyElement {
        let mut layout = self.style.apply(div());
        let mut interaction = std::mem::take(layout.interactivity());
        interaction.element_id = Some(("custom", self.id).into());
        Leaf {
            interaction,
            hook: Hook {
                route,
                id: self.hook,
                generation: self.generation,
                failure: failure.clone(),
            },
        }
        .into_any_element()
    }
}

struct Leaf {
    interaction: Interactivity,
    hook: Hook,
}

fn rgb_string(color: Hsla) -> String {
    let c = Rgba::from(color);
    let byte = |x: f32| (x * 255.).round() as u8;
    format!("#{:02x}{:02x}{:02x}", byte(c.r), byte(c.g), byte(c.b))
}

// Report the phase's style, not a copy of the incoming appearance. Auto and
// relative dimensions have no absolute value here; final geometry is separate.
fn details(style: &Style, hovered: bool, active: bool, window: &Window) -> Value {
    let rem = window.rem_size();
    let pixels = |v: AbsoluteLength| f32::from(v.to_pixels(rem));
    let definite = |v: DefiniteLength| match v {
        DefiniteLength::Absolute(a) => Some(pixels(a)),
        DefiniteLength::Fraction(_) => None,
    };
    let length = |v: Length| match v {
        Length::Definite(d) => definite(d),
        Length::Auto => None,
    };
    let background = style
        .background
        .as_ref()
        .and_then(Fill::color)
        .and_then(|color| color.as_solid())
        .map(rgb_string);
    let mut text = window.text_style();
    text.refine(&style.text);
    let decoration = if text.underline.is_some() {
        Some("underline")
    } else if text.strikethrough.is_some() {
        Some("strikethrough")
    } else {
        None
    };
    let align = match text.text_align {
        TextAlign::Left => "left",
        TextAlign::Center => "center",
        TextAlign::Right => "right",
    };
    json!({
        "background": background,
        "opacity": style.opacity.unwrap_or(1.),
        "visible": style.visibility != Visibility::Hidden && style.display != Display::None,
        "hovered": hovered,
        "active": active,
        "color": rgb_string(text.color),
        "font": text.font_family.to_string(),
        "font_size": pixels(text.font_size),
        "text_align": align,
        "decoration": decoration,
        "line_clamp": text.line_clamp,
        "truncate": text.text_overflow.is_some(),
        "border": style.border_color.map(rgb_string),
        "border_width": pixels(style.border_widths.top),
        "radius": pixels(style.corner_radii.top_left),
        "padding_x": definite(style.padding.left),
        "padding_y": definite(style.padding.top),
        "overflow": if style.overflow.x == Overflow::Hidden { "hidden" } else { "visible" },
        "width": length(style.size.width),
        "height": length(style.size.height),
        "min_width": length(style.min_size.width),
        "min_height": length(style.min_size.height),
        "max_width": length(style.max_size.width),
        "max_height": length(style.max_size.height),
        "left": length(style.inset.left),
        "top": length(style.inset.top),
        "grow": style.flex_grow,
    })
}

impl Element for Leaf {
    type RequestLayoutState = ();
    type PrepaintState = Option<Hitbox>;

    fn id(&self) -> Option<ElementId> {
        self.interaction.element_id.clone()
    }

    fn source_location(&self) -> Option<&'static std::panic::Location<'static>> {
        self.interaction.source_location()
    }

    fn request_layout(
        &mut self,
        id: Option<&GlobalElementId>,
        inspector: Option<&InspectorElementId>,
        window: &mut Window,
        cx: &mut App,
    ) -> (LayoutId, ()) {
        let hook = &self.hook;
        let layout =
            self.interaction
                .request_layout(id, inspector, window, cx, |mut style, window, cx| {
                    let payload = details(&style, false, false, window).to_string();
                    match hook.invoke::<Vec<f64>>("layout", payload) {
                        Ok(Some(size))
                            if size.len() == 2 && size.iter().all(|&v| v > 0. && v <= 65535.) =>
                        {
                            style.size.width = px(size[0] as f32).into();
                            style.size.height = px(size[1] as f32).into();
                        }
                        Ok(Some(_)) => {
                            hook.fail("invalid custom layout dimensions".into(), window, cx)
                        }
                        Ok(None) => (),
                        Err(error) => hook.fail(error, window, cx),
                    }
                    window.request_layout(style, [], cx)
                });
        (layout, ())
    }

    fn prepaint(
        &mut self,
        id: Option<&GlobalElementId>,
        inspector: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _: &mut (),
        window: &mut Window,
        cx: &mut App,
    ) -> Option<Hitbox> {
        let hook = &self.hook;
        let active = self.interaction.active.unwrap_or(false);
        self.interaction.prepaint(
            id,
            inspector,
            bounds,
            bounds.size,
            window,
            cx,
            |style, _, hitbox, window, cx| {
                let frame = json!([geometry(bounds), details(style, false, active, window)]);
                if let Err(error) = hook.invoke::<bool>("custom_prepaint", frame.to_string()) {
                    hook.fail(error, window, cx);
                }
                hitbox
            },
        )
    }

    fn paint(
        &mut self,
        id: Option<&GlobalElementId>,
        inspector: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        _: &mut (),
        hitbox: &mut Option<Hitbox>,
        window: &mut Window,
        cx: &mut App,
    ) {
        let hovered = hitbox.as_ref().is_some_and(|h| h.is_hovered(window));
        let active = self.interaction.active.unwrap_or(false);
        let hook = &self.hook;
        self.interaction.paint(
            id,
            inspector,
            bounds,
            hitbox.as_ref(),
            window,
            cx,
            |style, window, cx| {
                let frame = json!([geometry(bounds), details(style, hovered, active, window)]);
                hook.draw("custom_paint", frame.to_string(), bounds, window, cx);
            },
        );
    }
}
