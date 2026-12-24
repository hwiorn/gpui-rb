use super::*;

#[derive(Deserialize)]
#[serde(remote = "Anchor", rename_all = "snake_case")]
enum AnchorDef {
    TopLeft,
    TopCenter,
    TopRight,
    LeftCenter,
    RightCenter,
    BottomLeft,
    BottomCenter,
    BottomRight,
}

#[derive(Deserialize)]
#[serde(remote = "AnchoredPositionMode", rename_all = "lowercase")]
enum PositionMode {
    Window,
    Local,
}

#[derive(Deserialize, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Fit {
    Switch,
    Snap,
}

#[derive(Deserialize)]
#[serde(untagged)]
enum Margin {
    Uniform(f64),
    Edges([f64; 4]),
}

impl Margin {
    fn values(&self) -> [f64; 4] {
        match self {
            Self::Uniform(n) => [*n; 4],
            Self::Edges(edges) => *edges,
        }
    }
}

#[derive(Deserialize)]
struct Placement {
    #[serde(with = "AnchorDef")]
    anchor: Anchor,
    position: Option<[f64; 2]>,
    offset: [f64; 2],
    #[serde(with = "PositionMode")]
    position_mode: AnchoredPositionMode,
    fit: Fit,
    margin: Margin,
    attach: Option<[f64; 4]>,
    #[serde(with = "AnchorDef")]
    corner: Anchor,
    outside: Option<usize>,
    child: Box<Node>,
}

#[derive(Deserialize)]
#[serde(try_from = "Placement")]
pub(super) struct Anchored(Placement);

impl TryFrom<Placement> for Anchored {
    type Error = &'static str;

    fn try_from(p: Placement) -> Result<Self, Self::Error> {
        let bounded = |v: &f64| v.abs() <= 16_777_216.;
        if !p.offset.iter().all(bounded)
            || !p.position.iter().flatten().all(bounded)
            || !p.attach.iter().flatten().all(bounded)
            || p.margin
                .values()
                .iter()
                .any(|v| !bounded(v) || *v < 0. || (p.fit == Fit::Switch && *v != 0.))
        {
            return Err("invalid layer coordinates or margin");
        }
        if let Some([_, _, width, height]) = p.attach
            && (p.position.is_some() || width <= 0. || height <= 0.)
        {
            return Err("invalid layer attachment");
        }
        Ok(Self(p))
    }
}

impl Anchored {
    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let p = &self.0;
        let at = |[x, y]: [f64; 2]| point(px(x as f32), px(y as f32));
        let mut layer = anchored()
            .anchor(p.anchor)
            .position_mode(p.position_mode)
            .offset(at(p.offset));
        if let Some(position) = p.position {
            layer = layer.position(at(position));
        } else if let Some([x, y, w, h]) = p.attach {
            let target = Bounds::new(at([x, y]), size(px(w as f32), px(h as f32)));
            layer = layer.attach(target, p.corner);
        }
        if p.fit == Fit::Snap {
            let [top, right, bottom, left] = p.margin.values().map(|v| px(v as f32));
            layer = layer.snap_to_window_with_margin(Edges {
                top,
                right,
                bottom,
                left,
            });
        }

        let child = p.child.element(route, failure, window, cx);
        if let Some(id) = p.outside {
            let wrapped = div().occlude().child(child).on_mouse_down_out(cx.listener(
                move |view, _: &MouseDownEvent, window, cx| {
                    if view.failure.failed() || view.route != route {
                        return;
                    }
                    // Consume the entire dismissing press during capture. Otherwise
                    // a newly mounted control could receive its matching mouse-up.
                    cx.stop_propagation();
                    window.prevent_default();
                    let result = bridge().and_then(|module| {
                        module
                            .funcall::<_, _, Option<String>>("dispatch_layer_out", (route, id))
                            .map_err(|error| error.to_string())
                    });
                    interactive::finish(result, view, window, cx);
                },
            ));
            layer.child(wrapped).into_any_element()
        } else {
            layer.child(child).into_any_element()
        }
    }
}

#[derive(Deserialize)]
pub(super) struct Deferred {
    priority: u16,
    child: Box<Node>,
}

impl Deferred {
    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        deferred(self.child.element(route, failure, window, cx))
            .with_priority(usize::from(self.priority))
            .into_any_element()
    }
}
