use super::*;

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum DisplayMode {
    Block,
    Row,
    Column,
    Grid,
}

#[derive(Deserialize)]
struct WireDiv {
    display: DisplayMode,
    columns: Option<grid::Tracks>,
    rows: Option<grid::Tracks>,
    gap: u16,
    style: Appearance,
    group: Option<String>,
    group_hover: Option<String>,
    tooltip: Option<tooltip::Hint>,
    active: Option<u32>,
    #[serde(default)]
    card_child: bool,
    id: Option<usize>,
    click: Option<usize>,
    image_cache: Option<String>,
    provider: Option<image_store::Store>,
    hook: Option<usize>,
    generation: Option<u64>,
    #[serde(default)]
    order: bool,
    #[serde(default)]
    measure: bool,
    children: Vec<Node>,
}

#[derive(Deserialize)]
#[serde(try_from = "WireDiv")]
pub(super) struct Container(WireDiv);

impl TryFrom<WireDiv> for Container {
    type Error = &'static str;

    fn try_from(node: WireDiv) -> Result<Self, Self::Error> {
        if node.provider.is_some() && node.image_cache.is_some() {
            return Err("ambiguous div image cache");
        }
        if matches!(node.display, DisplayMode::Block) && node.gap != 0 {
            return Err("block div does not support gap");
        }
        if !matches!(node.display, DisplayMode::Grid)
            && (node.columns.is_some() || node.rows.is_some())
        {
            return Err("grid tracks require grid display");
        }
        for (value, limit) in [
            (&node.image_cache, 128),
            (&node.group, 128),
            (&node.group_hover, 128),
        ] {
            if value.as_ref().is_some_and(|s| {
                s.len() > limit || s.trim().is_empty() || s.chars().any(char::is_control)
            }) {
                return Err("invalid div group or tooltip");
            }
        }
        if node.group_hover.is_some() && node.style.hover.is_none() {
            return Err("group_hover requires a hover color");
        }
        if let Some(tooltip::Hint::Text(text)) = &node.tooltip
            && (text.len() > 4096 || text.trim().is_empty() || text.chars().any(char::is_control))
        {
            return Err("invalid div tooltip");
        }
        if node.active.is_some_and(|color| color > 0xffffff)
            || (node.card_child && node.click.is_none())
        {
            return Err("invalid div interaction");
        }
        if node.id.is_some()
            != (node.click.is_some() || node.tooltip.is_some() || node.active.is_some())
        {
            return Err("invalid div listener identity");
        }
        if node.hook.is_some() != node.generation.is_some()
            || node.hook.is_some() != (node.order || node.measure)
        {
            return Err("invalid div prepaint hook");
        }
        Ok(Self(node))
    }
}

impl Container {
    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let node = &self.0;
        let gap = px(node.gap.into());
        let layout = match node.display {
            DisplayMode::Block => gpui::div().block(),
            DisplayMode::Row => gpui::div().flex().flex_row().gap(gap),
            DisplayMode::Column => gpui::div().flex().flex_col().gap(gap),
            DisplayMode::Grid => grid::container(node.columns, node.rows, node.gap),
        };
        let mut layout = layout;
        if let Some(provider) = &node.provider {
            layout = layout.image_cache(provider.bind(window, cx));
        } else if let Some(key) = &node.image_cache {
            let name: SharedString = format!("gpui-rb:div:{key}").into();
            layout = layout.image_cache(image_cache::Retained(name));
        }
        if let (Some(id), Some(generation)) = (node.hook, node.generation) {
            let hook = drawing_hooks::Hook {
                route,
                id,
                generation,
                failure: failure.clone(),
            };
            if node.order {
                let count = node.children.len();
                let order = hook.clone();
                layout = layout.with_dynamic_prepaint_order(move |window, cx| {
                    order.order(count, window, cx).into_iter().collect()
                });
            }
            if node.measure {
                layout = layout.on_children_prepainted(move |bounds, window, cx| {
                    hook.bounds(bounds, window, cx)
                });
            }
        }
        let layout = node.style.apply_layout_without_hover(layout);
        let element = node
            .style
            .details
            .direct(layout)
            .when_some(node.group.clone(), |el, name| el.group(name))
            .when_some(node.style.hover.as_ref(), |el, hover| {
                match &node.group_hover {
                    Some(group) => el.group_hover(group.clone(), |s| hover.apply(s)),
                    None => el.hover(|s| hover.apply(s)),
                }
            })
            .children(
                node.children
                    .iter()
                    .map(|child| child.element(route, failure, window, cx)),
            );
        let Some(id) = node.id else {
            return element.into_any_element();
        };
        element
            .id(("div", id))
            .when_some(node.tooltip.as_ref(), |el, hint| {
                hint.install(el, cx.entity().downgrade())
            })
            .when_some(node.active, |el, color| el.active(|s| s.bg(rgb(color))))
            .when(node.card_child, |el| {
                el.on_mouse_down(MouseButton::Left, cx.listener(interactive::own_press()))
            })
            .when_some(node.click, |el, token| {
                el.cursor(
                    node.style
                        .details
                        .cursor()
                        .unwrap_or(CursorStyle::PointingHand),
                )
                .on_click(cx.listener(
                    move |view, event: &ClickEvent, window, cx| {
                        let event = interactive::Click::from(event);
                        if view.failure.failed() {
                            return;
                        }
                        cx.stop_propagation();
                        let result = bridge().and_then(|module| {
                            module
                                .funcall::<_, _, Option<String>>(
                                    "dispatch_div_click",
                                    (
                                        view.route,
                                        token,
                                        event.count,
                                        event.flags,
                                        event.key,
                                        event.place,
                                        event.first,
                                    ),
                                )
                                .map_err(|e| e.to_string())
                        });
                        interactive::finish(result, view, window, cx);
                    },
                ))
            })
            .into_any_element()
    }
}
