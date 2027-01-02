mod accessibility;
mod brush;
mod canvas_image;
mod chord;
mod container_query;
mod custom_element;
mod desktop;
mod div;
mod dock;
mod drag;
mod drawing;
mod drawing_hooks;
mod event_scope;
mod fonts;
mod geometry;
mod grid;
mod image_cache;
mod image_media;
mod image_provider;
mod image_store;
mod input;
mod interactive;
mod interactive_text;
mod layers;
mod lifecycle;
mod list_state;
mod lists;
mod menu;
mod open_urls;
mod panes;
mod pixel_surface;
mod quit_request;
mod rich_text;
mod scroll_handle;
mod shutdown;
mod slant;
mod sprite;
mod style_details;
mod svg_transform;
mod text_layout;
mod tooltip;
mod transition;
mod uniform;
mod video;
mod virtual_table;
mod web_view;
mod weight;
mod window_drag;
mod window_features;
use gpui::{prelude::*, *};
use lifecycle::WindowGroup;
use magnus::{Error, Ruby, function, prelude::*};
use serde::Deserialize;

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
enum Node {
    Accessible {
        id: accessibility::Identity,
        a11y: Box<accessibility::Semantics>,
        child: Box<Node>,
    },
    #[serde(rename = "container_query")]
    ContainerQuery(container_query::Query),
    #[serde(rename = "image_cache")]
    ImageCache(image_cache::Scope),
    #[serde(rename = "cached_image")]
    CachedImage(image_provider::CachedImage),
    #[serde(rename = "tab_group")]
    TabGroup {
        tab_index: u16,
        child: Box<Node>,
    },
    #[serde(rename = "native_view")]
    NativeView(window_features::Embedded),
    #[serde(rename = "web_view")]
    WebView(web_view::Shown),
    Div(div::Container),
    Anchored(layers::Anchored),
    Deferred(layers::Deferred),
    #[serde(rename = "event_scope")]
    EventScope(event_scope::Scope),
    Interactive(interactive::Surface),
    #[serde(rename = "rich_text")]
    RichText(rich_text::Paragraph),
    #[serde(rename = "text_layout")]
    TextLayout(text_layout::Probe),
    #[serde(rename = "interactive_text")]
    InteractiveText(interactive_text::Links),
    #[serde(rename = "file_drop")]
    FileDrop {
        id: usize,
        #[serde(default)]
        track_exit: bool,
        child: Box<Node>,
    },
    Auxiliary(drag::Auxiliary),
    Draggable(drag::Source),
    #[serde(rename = "drop_target")]
    DropTarget(drag::Target),
    #[serde(rename = "dock_tab")]
    DockTab(dock::Tab),
    #[serde(rename = "virtual_table")]
    VirtualTable(virtual_table::Table),
    List(lists::Items),
    #[serde(rename = "custom_element")]
    CustomElement(custom_element::Definition),
    #[serde(rename = "measured_canvas")]
    MeasuredCanvas(drawing_hooks::Surface),
    Canvas(drawing::Drawing),
    Surface(pixel_surface::PixelSurface),
    Video(video::Video),
    Transition(transition::Transition),
    Sprite(sprite::Sprite),
    Svg {
        source: String,
        #[serde(default, deserialize_with = "svg_tint")]
        tint: Option<u32>,
        #[serde(default, deserialize_with = "svg_rotation")]
        rotation: Option<f32>,
        transform: Option<svg_transform::Transform>,
        style: Appearance,
    },
    Image(image_media::Picture),
    Fade {
        id: usize,
        duration_ms: u64,
        child: Box<Node>,
    },
    Input {
        #[serde(default)]
        card_child: bool,
        id: usize,
        style: Appearance,
        content: String,
        placeholder: String,
        #[serde(default)]
        multiline: bool,
        #[serde(flatten)]
        options: input::Options,
        #[serde(default)]
        highlights: Vec<input::Highlight>,
        grab: Option<u64>,
    },
    Center {
        style: Appearance,
        gap: f32,
        children: Vec<Node>,
    },
    Grid {
        style: Appearance,
        gap: u16,
        columns: grid::Tracks,
        rows: Option<grid::Tracks>,
        children: Vec<Node>,
    },
    Scroll(scroll_handle::Viewport),
    #[serde(rename = "scroll_anchor")]
    ScrollAnchor(scroll_handle::Marker),
    Split(panes::Split),
    Root {
        notice: Option<desktop::Notice>,
        blur: Option<u64>,
        #[serde(default)]
        shortcuts: std::collections::HashMap<String, usize>,
        style: Appearance,
        children: Vec<Node>,
    },
    Column {
        style: Appearance,
        gap: f32,
        children: Vec<Node>,
    },
    Row {
        style: Appearance,
        gap: f32,
        children: Vec<Node>,
    },
    Text {
        id: Option<String>,
        style: Appearance,
        content: String,
        size: f32,
        #[serde(default)]
        inherit_size: bool,
        weight: weight::Weight,
    },
    Button {
        #[serde(default)]
        card_child: bool,
        a11y: Option<Box<accessibility::Semantics>>,
        #[serde(default)]
        disabled: bool,
        #[serde(flatten)]
        hints: tooltip::Options,
        tab_stop: Option<bool>,
        tab_index: Option<u16>,
        hover_id: Option<usize>,
        focus_key: Option<String>,
        grab: Option<u64>,
        focus: Option<u32>,
        focus_visible: Option<u32>,
        active: Option<u32>,
        appearance: Option<Box<Node>>,
        style: Appearance,
        label: String,
        id: usize,
    },
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum CrossAlign {
    Start,
    Center,
    End,
    Stretch,
    Baseline,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum MainAlign {
    Start,
    Center,
    End,
    Between,
    Around,
    Evenly,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum LabelAlign {
    Left,
    Center,
    Right,
}

#[derive(Deserialize, Clone, Copy)]
#[serde(rename_all = "lowercase")]
enum Decoration {
    Underline,
    Strikethrough,
}

#[derive(Deserialize, Clone, Copy)]
#[serde(rename_all = "lowercase")]
enum Clipping {
    Visible,
    Hidden,
}

#[derive(Deserialize)]
struct Appearance {
    #[serde(flatten)]
    grid_placement: grid::Placement,
    decoration: Option<Decoration>,
    line_clamp: Option<std::num::NonZeroU16>,
    overflow: Option<Clipping>,
    padding_x: Option<geometry::Space>,
    padding_y: Option<geometry::Space>,
    text_align: Option<LabelAlign>,
    truncate: Option<style_details::Truncation>,
    #[serde(flatten)]
    details: style_details::Details,
    #[serde(flatten, deserialize_with = "geometry::Geometry::checked")]
    geometry: geometry::Geometry,
    opacity: Option<f32>,
    border_width: Option<f32>,
    grow: Option<f32>,
    align: Option<CrossAlign>,
    justify: Option<MainAlign>,
    wrap: Option<style_details::Wrapping>,
    font: Option<String>,
    background: Option<brush::Fill>,
    color: Option<brush::Color>,
    border: Option<brush::Color>,
    hover: Option<brush::Hover>,
    shadow: Option<brush::Shadows>,
    padding: Option<geometry::Space>,
    radius: Option<f32>,
    width: Option<geometry::Dimension>,
    height: Option<geometry::Dimension>,
}

impl Appearance {
    fn apply(&self, el: Div) -> Div {
        self.apply_without_hover(el)
            .when_some(self.hover.as_ref(), |el, hover| {
                el.hover(|s| hover.apply(s))
            })
    }

    fn apply_without_hover(&self, el: Div) -> Div {
        self.apply_box(el).when_some(self.truncate, |e, truncate| {
            truncate.apply(e, self.line_clamp.is_some())
        })
    }

    fn apply_box(&self, el: Div) -> Div {
        let el = self.geometry.apply(el);
        let el = self.grid_placement.apply(el);
        el.when(matches!(self.overflow, Some(Clipping::Hidden)), |e| {
            e.overflow_hidden()
        })
        .when_some(self.line_clamp, |e, n| e.line_clamp(n.get() as usize))
        .when_some(self.decoration, |e, d| match d {
            Decoration::Underline => e.underline(),
            Decoration::Strikethrough => e.line_through(),
        })
        .when_some(self.background, |e, fill| e.bg(fill.background()))
        .when_some(self.shadow.as_ref(), |e, shadows| {
            e.shadow(shadows.0.clone())
        })
        .when_some(self.color, |e, c| e.text_color(c.0))
        .when_some(self.border, |e, c| {
            e.border(px(self.details.border_width(self.border_width)))
                .border_color(c.0)
        })
        .when_some(self.opacity, |e, n| e.opacity(n))
        .when_some(self.padding, |e, n| e.p(n.0))
        .when_some(self.padding_x, |e, n| e.px(n.0))
        .when_some(self.padding_y, |e, n| e.py(n.0))
        .when_some(self.text_align, |e, align| match align {
            LabelAlign::Left => e.text_left(),
            LabelAlign::Center => e.text_center(),
            LabelAlign::Right => e.text_right(),
        })
        .when_some(self.radius, |e, n| e.rounded(px(n)))
        .when_some(self.width, |e, n| e.w(n.length()))
        .when_some(self.height, |e, n| e.h(n.length()))
        .when_some(self.grow, |e, n| e.flex_grow(n))
        .when_some(self.font.as_ref(), |e, family| {
            e.font_family(family.clone())
        })
        .map(|e| self.details.apply(e, self.border.is_some()))
    }

    fn apply_layout(&self, el: Div) -> Div {
        self.apply_layout_without_hover(el)
            .when_some(self.hover.as_ref(), |el, hover| {
                el.hover(|s| hover.apply(s))
            })
    }

    fn apply_layout_without_hover(&self, el: Div) -> Div {
        self.apply_without_hover(el)
            .when_some(self.align, |e, align| match align {
                CrossAlign::Start => e.items_start(),
                CrossAlign::Center => e.items_center(),
                CrossAlign::End => e.items_end(),
                CrossAlign::Stretch => e.items_stretch(),
                CrossAlign::Baseline => e.items_baseline(),
            })
            .when_some(self.justify, |e, justify| match justify {
                MainAlign::Start => e.justify_start(),
                MainAlign::Center => e.justify_center(),
                MainAlign::End => e.justify_end(),
                MainAlign::Between => e.justify_between(),
                MainAlign::Around => e.justify_around(),
                MainAlign::Evenly => e.justify_evenly(),
            })
            .when_some(self.wrap, |e, wrap| wrap.apply(e))
    }
}

actions!(navigation, [NextControl, PreviousControl]);

fn bind_navigation(cx: &mut App) {
    cx.bind_keys([
        KeyBinding::new("tab", NextControl, None),
        KeyBinding::new("shift-tab", PreviousControl, None),
    ]);
}

struct View {
    route: u64,
    focus: FocusHandle,
    root: Node,
    failure: WindowGroup,
    gestures: interactive::Gestures,
    services: desktop::Services,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Update {
    Patch(Vec<(usize, Node)>),
    Replace(Box<Node>),
}

fn apply_update(root: &mut Node, json: &str) -> Result<(), String> {
    let update: Update = serde_json::from_str(json).map_err(|e| e.to_string())?;
    match update {
        Update::Replace(frame) => {
            if !matches!(frame.as_ref(), Node::Root { .. }) {
                return Err("expected replacement root".into());
            }
            *root = *frame;
        }
        Update::Patch(changes) => {
            let Node::Root { children, .. } = root else {
                return Err("expected patch target root".into());
            };
            if changes
                .iter()
                .any(|(i, node)| *i >= children.len() || matches!(node, Node::Root { .. }))
            {
                return Err("invalid child patch".into());
            }
            for (index, child) in changes {
                children[index] = child;
            }
        }
    }
    Ok(())
}

fn bridge() -> Result<magnus::RModule, String> {
    let ruby = Ruby::get().map_err(|e| e.to_string())?;
    let module: magnus::RModule = ruby
        .class_object()
        .const_get("GPUI")
        .map_err(|e| e.to_string())?;
    Ok(module)
}

fn click(route: u64, id: usize, event: interactive::Click, root: &mut Node) -> Result<(), String> {
    let json: String = bridge()?
        .funcall(
            "dispatch_click",
            (
                route,
                id,
                event.count,
                event.flags,
                event.key,
                event.place,
                event.first,
            ),
        )
        .map_err(|e| e.to_string())?;
    apply_update(root, &json)
}

/// Runs only on the owning Ruby thread. Rust stores no Ruby values across ticks.
fn tick(cx: &mut App, group: &WindowGroup) -> Result<bool, String> {
    type Routed = Vec<(u64, String)>;
    type Openings = Vec<(usize, String)>;
    let (updates, effects, openings, busy): (Routed, Routed, Openings, bool) = bridge()?
        .funcall("dispatch_tick", ())
        .map_err(|e| e.to_string())?;
    // Register child openings before executing a close request from the owner.
    // The app must stay alive until asynchronous opens have settled.
    for (index, json) in openings {
        if group.quitting() {
            break;
        }
        let frame = decode_frame(&json)?;
        group.opening()?;
        open_frame(index, frame, group.clone(), cx);
    }
    if updates.is_empty() && effects.is_empty() {
        return Ok(busy);
    }
    let windows = cx.windows();
    for (route, json) in updates {
        let Some(handle) = windows.iter().find(|h| h.window_id().as_u64() == route) else {
            continue;
        };
        let view = handle.downcast::<View>().ok_or("unexpected window type")?;
        view.update(cx, |view, _, cx| {
            apply_update(&mut view.root, &json)?;
            cx.notify();
            Ok::<(), String>(())
        })
        .map_err(|e| e.to_string())??;
    }
    // Immediate replies (clipboard) can enqueue work during this tick.
    let pending = !effects.is_empty();
    desktop::execute(effects, cx)?;
    Ok(busy || pending)
}

struct ButtonHint(String);

impl Render for ButtonHint {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div()
            .p(px(6.))
            .rounded(px(4.))
            .bg(rgb(0x202124))
            .text_color(white())
            .child(self.0.clone())
    }
}

fn svg_tint<'de, D: serde::Deserializer<'de>>(de: D) -> Result<Option<u32>, D::Error> {
    let value = u32::deserialize(de)?;
    if value > 0xffffff {
        return Err(serde::de::Error::custom("invalid SVG tint"));
    }
    Ok(Some(value))
}

fn svg_rotation<'de, D: serde::Deserializer<'de>>(de: D) -> Result<Option<f32>, D::Error> {
    let value = f64::deserialize(de)?;
    if !(-360.0..=360.0).contains(&value) {
        return Err(serde::de::Error::custom("invalid SVG rotation"));
    }
    Ok(Some(value as f32))
}

impl Node {
    fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        match self {
            Self::NativeView(view) => view.element(window, cx),
            Self::WebView(page) => page.element(window, cx),
            Self::Grid {
                style,
                gap,
                columns,
                rows,
                children,
            } => style
                .apply_layout(grid::container(Some(*columns), *rows, *gap))
                .children(
                    children
                        .iter()
                        .map(|n| n.element(route, failure, window, cx)),
                )
                .into_any_element(),
            Self::Center {
                style,
                gap,
                children,
            } => style
                .apply(
                    div()
                        .size_full()
                        .flex()
                        .flex_col()
                        .items_center()
                        .justify_center()
                        .gap(px(*gap)),
                )
                .children(
                    children
                        .iter()
                        .map(|n| n.element(route, failure, window, cx)),
                )
                .into_any_element(),
            Self::Scroll(viewport) => viewport.element(route, failure, window, cx),
            Self::ScrollAnchor(marker) => marker.element(route, failure, window, cx),
            Self::Split(split) => split.element(route, failure, window, cx),
            Self::Root {
                style,
                children,
                notice,
                ..
            } => style
                .apply(div().size_full().flex().flex_col().text_size(px(14.)))
                .children(
                    children
                        .iter()
                        .map(|n| n.element(route, failure, window, cx)),
                )
                .when_some(notice.as_ref(), |d, n| d.child(n.element()))
                .into_any_element(),
            Self::FileDrop {
                id,
                child,
                track_exit,
            } => desktop::files(
                *id,
                *track_exit,
                child.element(route, failure, window, cx),
                cx,
            ),
            Self::Auxiliary(el) => el.element(route, failure, window, cx),
            Self::Draggable(source) => source.element(route, failure, window, cx),
            Self::DropTarget(target) => target.element(route, failure, window, cx),
            Self::DockTab(tab) => tab.element(route, cx),
            Self::VirtualTable(table) => table.element(failure.clone(), window, cx),
            Self::ContainerQuery(query) => query.element(route, failure, cx),
            Self::ImageCache(scope) => scope.element(route, failure, window, cx),
            Self::CachedImage(image) => image.element(),
            Self::List(items) => items.element(route, failure.clone(), window, cx),
            Self::Div(container) => container.element(route, failure, window, cx),
            Self::Anchored(layer) => layer.element(route, failure, window, cx),
            Self::Deferred(layer) => layer.element(route, failure, window, cx),
            Self::EventScope(scope) => scope.element(route, failure, window, cx),
            Self::Interactive(surface) => surface.element(route, failure, window, cx),
            Self::CustomElement(leaf) => leaf.element(route, failure),
            Self::MeasuredCanvas(surface) => surface.element(route, failure),
            Self::Canvas(drawing) => drawing.element(),
            Self::Surface(surface) => surface.element(window, failure),
            Self::RichText(paragraph) => paragraph.element(window),
            Self::TextLayout(probe) => probe.element(window, cx),
            Self::InteractiveText(links) => links.element(cx),
            Self::Video(video) => video.element(window, cx, failure),
            Self::Transition(item) => item.element(route, failure, window, cx),
            Self::Sprite(mark) => mark.element(),
            Self::Svg {
                source,
                style,
                tint,
                rotation,
                transform,
            } if tint.is_some() || rotation.is_some() || transform.is_some() => {
                let icon = svg()
                    .data(source.as_bytes())
                    .w(style
                        .width
                        .map_or_else(|| px(24.).into(), geometry::Dimension::icon))
                    .h(style
                        .height
                        .map_or_else(|| px(24.).into(), geometry::Dimension::icon))
                    .when_some(*tint, |icon, color| icon.text_color(rgb(color)));
                let graphic = match transform {
                    Some(props) => {
                        props.apply(icon, rotation.unwrap_or_default(), route, failure, cx)
                    }
                    None => icon
                        .when_some(*rotation, |icon, degrees| {
                            icon.with_transformation(Transformation::rotate(radians(
                                degrees.to_radians(),
                            )))
                        })
                        .into_any_element(),
                };
                style.apply(div()).child(graphic).into_any_element()
            }
            Self::Svg { source, style, .. } => style
                .apply(div())
                .overflow_hidden()
                .child(
                    img(std::sync::Arc::new(Image::from_bytes(
                        ImageFormat::Svg,
                        source.as_bytes().to_vec(),
                    )))
                    .when(style.width.is_some(), |i| i.w_full())
                    .when(style.height.is_some(), |i| i.h_full()),
                )
                .into_any_element(),
            Self::Image(image) => image.element(route, failure, window, cx),
            Self::Fade {
                id,
                duration_ms,
                child,
            } => div()
                .child(child.element(route, failure, window, cx))
                .with_animation(
                    ("fade", *id),
                    Animation::new(std::time::Duration::from_millis(*duration_ms)),
                    |element, progress| element.opacity(progress),
                )
                .into_any_element(),
            Self::Input {
                card_child,
                id,
                style,
                content,
                placeholder,
                multiline,
                options,
                highlights,
                grab,
            } => style
                .apply(div().w_full().cursor(CursorStyle::IBeam))
                .when(*card_child, |el| {
                    el.on_any_mouse_down(cx.listener(interactive::take_press()))
                        .on_mouse_down(MouseButton::Left, cx.listener(interactive::own_press()))
                })
                .child(input::element(
                    *id,
                    content,
                    placeholder,
                    *multiline,
                    *options,
                    highlights,
                    (route, failure, *grab),
                    window,
                    cx,
                ))
                .into_any_element(),
            Self::Column {
                style,
                gap,
                children,
            }
            | Self::Row {
                style,
                gap,
                children,
            } => {
                let layout = style.apply_layout(div().flex().gap(px(*gap)));
                let layout = if matches!(self, Self::Row { .. }) {
                    layout.flex_row()
                } else {
                    layout.flex_col()
                };
                style
                    .details
                    .direct(layout)
                    .children(
                        children
                            .iter()
                            .map(|n| n.element(route, failure, window, cx)),
                    )
                    .into_any_element()
            }
            Self::Text {
                id,
                style,
                content,
                size,
                inherit_size,
                weight,
            } => style
                .apply(div())
                .when(!*inherit_size, |d| d.text_size(px(*size)))
                .when_some(weight.label(), |d, weight| d.font_weight(weight))
                .child({
                    let plain = gpui::Text::new_inaccessible(content.clone().into());
                    match id {
                        Some(id) => plain.with_id(SharedString::from(format!("ruby-text:{id}"))),
                        None => plain,
                    }
                })
                .into_any_element(),
            Self::Accessible { id, a11y, child } => a11y
                .apply(div().id(id.element_id()), false, cx)
                .child(child.element(route, failure, window, cx))
                .into_any_element(),
            Self::TabGroup { tab_index, child } => div()
                .id(("group", *tab_index as usize))
                .tab_index(*tab_index as isize)
                .tab_group()
                .tab_stop(false)
                .child(child.element(route, failure, window, cx))
                .into_any_element(),
            Self::Button {
                card_child,
                a11y,
                disabled,
                hints,
                tab_stop,
                tab_index,
                hover_id,
                focus_key,
                grab,
                focus,
                focus_visible,
                active,
                style,
                label,
                id,
                appearance,
            } => {
                let id = *id;
                let card_child = *card_child;
                let element_id = match focus_key {
                    Some(key) => ElementId::from(SharedString::from(key.clone())),
                    None => ("button", id).into(),
                };
                // Keep the handle while disabled, so the button does not lose the focus.
                let handle = {
                    let key = ElementId::NamedChild(
                        std::sync::Arc::new(element_id.clone()),
                        "focus".into(),
                    );
                    let state = window.use_keyed_state(key, cx, |_, cx| cx.focus_handle());
                    let mut handle = state.read(cx).clone().tab_stop(tab_stop.unwrap_or(true));
                    if let Some(index) = tab_index {
                        handle = handle.tab_index(*index as isize);
                    }
                    if !*disabled {
                        failure.grab(route, *grab, &handle, window, cx);
                    }
                    handle
                };
                let button = style
                    .apply_box(div())
                    .id(element_id)
                    .role(Role::Button)
                    .aria_label(label.clone());
                hints
                    .install(button, cx)
                    .when(card_child && *disabled, |b| {
                        b.on_mouse_down(MouseButton::Left, cx.listener(interactive::own_press()))
                    })
                    .when_some(a11y.as_ref(), |button, info| {
                        info.apply(button, *disabled, cx)
                    })
                    .when(*disabled && a11y.is_none(), |button| {
                        button
                            .a11y_synthetic_children(|builder| builder.parent_node().set_disabled())
                    })
                    .when(*disabled, |button| button.opacity(0.5))
                    .when(!*disabled, |button| {
                        // GPUI turns Enter/Space key-up on the focused control into one click.
                        hints
                            .interactive(button)
                            .when(card_child, |b| {
                                b.on_any_mouse_down(cx.listener(interactive::take_press()))
                            })
                            .track_focus(&handle)
                            .when_some(
                                focus.or_else(|| focus_visible.is_none().then_some(0x265fa8)),
                                |b, c| b.focus(|s| s.border_color(rgb(c))),
                            )
                            .when_some(*focus_visible, |b, c| {
                                b.focus_visible(|s| s.border_color(rgb(c)))
                            })
                            .when_some(*active, |b, c| b.active(|s| s.bg(rgb(c))))
                            .when_some(*hover_id, |b, token| {
                                b.on_hover(cx.listener(move |view, entered: &bool, window, cx| {
                                    if view.failure.failed() {
                                        return;
                                    }
                                    let result = bridge().and_then(|module| {
                                        module
                                            .funcall::<_, _, Option<String>>(
                                                "dispatch_hover",
                                                (view.route, token, *entered),
                                            )
                                            .map_err(|e| e.to_string())
                                    });
                                    interactive::finish(result, view, window, cx);
                                }))
                            })
                            .cursor(style.details.cursor().unwrap_or(CursorStyle::PointingHand))
                            .when_some(style.hover.as_ref(), |b, hover| b.hover(|h| hover.apply(h)))
                            .on_click(cx.listener(move |view, event: &ClickEvent, window, cx| {
                                if card_child {
                                    cx.stop_propagation();
                                }
                                view.press(id, event.into(), window, cx)
                            }))
                    })
                    .child(match appearance {
                        Some(face) => face.element(route, failure, window, cx),
                        None => div()
                            .when_some(style.truncate.filter(|cut| cut.enabled()), |d, cut| {
                                cut.apply(d.w_full(), style.line_clamp.is_some())
                            })
                            .child(label.clone())
                            .into_any_element(),
                    })
                    .into_any_element()
            }
        }
    }
}

impl View {
    fn shortcut(&mut self, event: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        if self.services.chords.claimed() {
            cx.stop_propagation();
            return;
        }
        if event.is_held || event.prefer_character_input {
            return;
        }
        let Node::Root { shortcuts, .. } = &self.root else {
            return;
        };
        let key = &event.keystroke;
        let m = key.modifiers;
        let mut chord = String::new();
        for (pressed, prefix) in [
            (m.platform, "cmd-"),
            (m.control, "ctrl-"),
            (m.alt, "alt-"),
            (m.shift, "shift-"),
        ] {
            if pressed {
                chord.push_str(prefix);
            }
        }
        chord.push_str(&key.key.to_ascii_lowercase());
        if let Some(&id) = shortcuts.get(&chord) {
            cx.stop_propagation();
            window.prevent_default();
            self.activate(id, window, cx);
        }
    }

    fn watch(&mut self, observe: Observers, window: &mut Window, cx: &mut Context<Self>) {
        if observe.size && !self.failure.failed() {
            self.watch_size(window, cx);
        }
        if observe.activation && !self.failure.failed() {
            self.watch_activation(window, cx);
        }
        if observe.close && !self.failure.failed() {
            self.watch_close(window, cx);
        }
        if observe.appearance && !self.failure.failed() {
            cx.observe_window_appearance(window, Self::send_appearance)
                .detach();
            self.send_appearance(window, cx);
        }
        if observe.keys && !self.failure.failed() {
            cx.observe_keystrokes(|view, event, window, cx| {
                // Observers hear every window of the application.
                if window.window_handle().window_id().as_u64() == view.route {
                    view.send_keystroke(&event.keystroke, cx);
                }
            })
            .detach();
        }
        if observe.visibility && !self.failure.failed() {
            let view = cx.weak_entity();
            window
                .observe_window_visibility(move |visibility, _, cx| {
                    let _ = view.update(cx, |view, cx| {
                        view.send_visibility(visibility.is_visible(), cx)
                    });
                })
                .detach();
        }
        if observe.intercept && !self.failure.failed() {
            self.watch_intercept(cx);
        }
        if observe.system && !self.failure.failed() {
            self.watch_system(window, cx);
        }
    }

    fn watch_size(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        cx.observe_window_bounds(window, Self::send_size).detach();
        self.send_size(window, cx);
    }

    fn send_size(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.failure.failed() {
            return;
        }
        let size = window.viewport_size();
        let width = f32::from(size.width).round() as u32;
        let height = f32::from(size.height).round() as u32;
        match bridge().and_then(|module| {
            module
                .funcall::<_, _, bool>("dispatch_viewport", (self.route, width, height))
                .map_err(|e| e.to_string())
        }) {
            Ok(true) => self.failure.wake(cx),
            Ok(false) => {}
            Err(message) => self.failure.fail(message, cx),
        }
    }

    fn watch_activation(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        cx.observe_window_activation(window, Self::send_activation)
            .detach();
        if window.is_window_active() {
            self.send_activation(window, cx);
        }
    }

    fn send_activation(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.failure.failed() {
            return;
        }
        match bridge().and_then(|module| {
            module
                .funcall::<_, _, bool>(
                    "dispatch_activation",
                    (self.route, window.is_window_active()),
                )
                .map_err(|e| e.to_string())
        }) {
            Ok(true) => self.failure.wake(cx),
            Ok(false) => {}
            Err(message) => self.failure.fail(message, cx),
        }
    }

    fn send_visibility(&mut self, visible: bool, cx: &mut Context<Self>) {
        if self.failure.failed() {
            return;
        }
        match bridge().and_then(|module| {
            module
                .funcall::<_, _, bool>("dispatch_visibility", (self.route, visible))
                .map_err(|e| e.to_string())
        }) {
            Ok(true) => self.failure.wake(cx),
            Ok(false) => {}
            Err(message) => self.failure.fail(message, cx),
        }
    }

    fn watch_intercept(&mut self, cx: &mut Context<Self>) {
        let view = cx.weak_entity();
        let route = self.route;
        // GPUI keeps an interceptor until its subscription drops, so the view owns it.
        self.services.intercept = Some(cx.intercept_keystrokes(move |event, window, cx| {
            // Interceptors hear every window of the application.
            if window.window_handle().window_id().as_u64() != route {
                return;
            }
            let consumed = view.update(cx, |view, cx| view.send_intercept(&event.keystroke, cx));
            if consumed.unwrap_or(false) {
                cx.stop_propagation();
            }
        }));
    }

    fn send_intercept(&mut self, stroke: &gpui::Keystroke, cx: &mut Context<Self>) -> bool {
        if self.failure.failed() {
            return false;
        }
        match bridge().and_then(|module| {
            module
                .funcall::<_, _, bool>(
                    "dispatch_key_intercept",
                    (
                        self.route,
                        stroke.key.as_str(),
                        modifier_flags(stroke),
                        stroke.key_char.as_deref(),
                    ),
                )
                .map_err(|e| e.to_string())
        }) {
            Ok(consumed) => {
                self.failure.wake(cx);
                consumed
            }
            Err(message) => {
                self.failure.fail(message, cx);
                false
            }
        }
    }

    fn send_keystroke(&mut self, stroke: &gpui::Keystroke, cx: &mut Context<Self>) {
        if self.failure.failed() {
            return;
        }
        let flags = modifier_flags(stroke);
        match bridge().and_then(|module| {
            module
                .funcall::<_, _, bool>(
                    "dispatch_keystroke",
                    (
                        self.route,
                        stroke.key.as_str(),
                        flags,
                        stroke.key_char.as_deref(),
                    ),
                )
                .map_err(|e| e.to_string())
        }) {
            Ok(true) => self.failure.wake(cx),
            Ok(false) => {}
            Err(message) => self.failure.fail(message, cx),
        }
    }

    fn send_appearance(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.failure.failed() {
            return;
        }
        match bridge().and_then(|module| {
            module
                .funcall::<_, _, bool>(
                    "dispatch_appearance",
                    (self.route, desktop::appearance(window)),
                )
                .map_err(|e| e.to_string())
        }) {
            Ok(true) => self.failure.wake(cx),
            Ok(false) => {}
            Err(message) => self.failure.fail(message, cx),
        }
    }

    fn watch_system(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let send = |event: &'static str, cx: &Context<Self>| {
            let view = cx.weak_entity();
            move |cx: &mut App| {
                // A closed window has no view left to notify.
                let _ = view.update(cx, |view, cx| view.send_system(event, cx));
            }
        };
        self.services.events = vec![
            // GPUI's test platform cannot send these three; script/api_map.rb guards them.
            cx.on_system_sleep(send("sleep", cx)),
            cx.on_system_wake(send("wake", cx)),
            cx.on_thermal_state_change(send("thermal", cx)),
            cx.on_keyboard_layout_change(send("keyboard_layout", cx)),
            cx.on_text_scale_factor_change(send("text_scale", cx)),
            cx.observe_displays({
                let send = send("displays", cx);
                move |_, cx| send(cx)
            }),
            window.observe_window_display({
                let send = send("window_display", cx);
                move |_, cx| send(cx)
            }),
            window.observe_button_layout_changed({
                let send = send("button_layout", cx);
                move |_, cx| send(cx)
            }),
        ];
    }

    fn send_system(&mut self, event: &str, cx: &mut Context<Self>) {
        if self.failure.failed() {
            return;
        }
        match bridge().and_then(|module| {
            module
                .funcall::<_, _, bool>("dispatch_system_event", (self.route, event))
                .map_err(|e| e.to_string())
        }) {
            Ok(true) => self.failure.wake(cx),
            Ok(false) => {}
            Err(message) => self.failure.fail(message, cx),
        }
    }

    fn watch_close(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let (route, group) = (self.route, self.failure.clone());
        window.on_window_should_close(cx, move |_, cx| {
            if group.failed() {
                return true;
            }
            match bridge().and_then(|module| {
                module
                    .funcall::<_, _, bool>("dispatch_close_request", (route,))
                    .map_err(|e| e.to_string())
            }) {
                Ok(close_now) => {
                    // Ruby queued an accepted close behind the callback's other work.
                    group.wake(cx);
                    close_now
                }
                Err(message) => {
                    // The group closes every window before Ruby raises again.
                    group.fail(message, cx);
                    false
                }
            }
        });
    }

    fn activate(&mut self, id: usize, window: &mut Window, cx: &mut Context<Self>) {
        self.press(id, interactive::Click::default(), window, cx);
    }

    fn press(
        &mut self,
        id: usize,
        event: interactive::Click,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if self.failure.failed() {
            return;
        }
        let result = click(self.route, id, event, &mut self.root);
        self.apply_result(result, window, cx);
    }

    fn apply_result(
        &mut self,
        result: Result<(), String>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        match result {
            Ok(()) => {
                self.failure.wake(cx);
                cx.notify();
            }
            Err(message) => {
                self.failure.fail(message, cx);
                window.remove_window();
            }
        }
    }
}

impl Render for View {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        canvas_image::begin_draw();
        let view = cx.entity().downgrade();
        let cursor = self.services.cursor;
        let (drag, route) = (self.failure.drag.clone(), self.route);
        if let Node::Root { blur, .. } = &self.root {
            // The window's own handle keeps shortcuts working without a focused control.
            self.failure
                .grab(self.route, *blur, &self.focus, window, cx);
        }
        div()
            .id("app")
            .track_focus(&self.focus)
            .capture_key_down(cx.listener(|view, _, _, _| view.services.chords.begin_key()))
            .on_key_down(cx.listener(Self::shortcut))
            .on_action(cx.listener(Self::invoke_menu))
            .on_action(cx.listener(|_, _: &NextControl, window, cx| window.focus_next(cx)))
            .on_action(cx.listener(|_, _: &PreviousControl, window, cx| window.focus_prev(cx)))
            .size_full()
            .child(
                // A raw listener also sees presses on popups that cover this element.
                canvas(
                    |_, _, _| {},
                    move |_, _, window, _| {
                        if let Some(cursor) = cursor {
                            window.set_window_cursor_style(cursor);
                        }
                        drag.listen(route, window);
                        window.on_mouse_event(move |e: &MouseDownEvent, phase, _, cx| {
                            if phase.capture() {
                                let _ = view.update(cx, |view, _| view.gestures.begin(e.button));
                            }
                        });
                    },
                )
                .absolute()
                .size_0(),
            )
            .child(self.root.element(self.route, &self.failure, window, cx))
    }
}

#[derive(Deserialize)]
struct Frame {
    #[serde(default)]
    menus: Vec<menu::Definition>,
    #[serde(default)]
    dock: Option<menu::Definition>,
    window: WindowSettings,
    #[serde(flatten)]
    root: Node,
}

fn modifier_flags(stroke: &gpui::Keystroke) -> u8 {
    let held = stroke.modifiers;
    [
        held.shift,
        held.alt,
        held.control,
        held.platform,
        held.function,
    ]
    .into_iter()
    .enumerate()
    .fold(0u8, |flags, (bit, on)| flags | (u8::from(on) << bit))
}

#[derive(Clone, Copy, Deserialize)]
struct Observers {
    #[serde(default, rename = "observe_size")]
    size: bool,
    #[serde(default, rename = "observe_activation")]
    activation: bool,
    #[serde(default, rename = "observe_close")]
    close: bool,
    #[serde(default, rename = "observe_system")]
    system: bool,
    #[serde(default, rename = "observe_appearance")]
    appearance: bool,
    #[serde(default, rename = "observe_keys")]
    keys: bool,
    #[serde(default, rename = "observe_visibility")]
    visibility: bool,
    #[serde(default, rename = "observe_intercept")]
    intercept: bool,
}

#[derive(Deserialize)]
struct WindowSettings {
    #[serde(default)]
    features: Option<window_features::Features>,
    identity: Option<desktop::Identity>,
    #[serde(flatten)]
    observe: Observers,
    title: String,
    size: Option<[u16; 2]>,
    fullscreen: bool,
    resizable: bool,
}

fn decode_frame(json: &str) -> Result<Frame, String> {
    let frame: Frame = serde_json::from_str(json).map_err(|e| e.to_string())?;
    if !matches!(frame.root, Node::Root { .. }) {
        return Err("expected root frame".into());
    }
    if let Some(features) = &frame.window.features {
        features.validate(frame.window.size)?;
    }
    Ok(frame)
}

fn parse_frame(ruby: &Ruby, json: &str) -> Result<Frame, Error> {
    decode_frame(json).map_err(|e| Error::new(ruby.exception_arg_error(), e))
}

fn validate_update(ruby: &Ruby, frame: String, update: String) -> Result<(), Error> {
    let mut root = parse_frame(ruby, &frame)?.root;
    apply_update(&mut root, &update).map_err(|e| Error::new(ruby.exception_arg_error(), e))
}

fn validate(ruby: &Ruby, json: String) -> Result<(), Error> {
    parse_frame(ruby, &json).map(drop)
}

fn open_frame(index: usize, frame: Frame, failure: WindowGroup, cx: &mut App) {
    let Frame {
        window, mut root, ..
    } = frame;
    let observe = window.observe;
    let window_bounds = window
        .size
        .or_else(|| window.fullscreen.then_some([800, 600]))
        .map(|[w, h]| {
            let bounds = Bounds::centered(None, size(px(w as f32), px(h as f32)), cx);
            if window.fullscreen {
                WindowBounds::Fullscreen(bounds)
            } else {
                WindowBounds::Windowed(bounds)
            }
        });
    let mut options = WindowOptions {
        window_bounds,
        is_resizable: window.resizable,
        titlebar: Some(TitlebarOptions {
            title: Some(window.title.into()),
            ..Default::default()
        }),
        ..Default::default()
    };
    options.app_id = window.identity.as_ref().map(desktop::Identity::app_id);
    if let Some(features) = &window.features
        && let Err(message) = features.apply(&mut options, cx)
    {
        failure.opened(Err(message), cx);
        return;
    }
    let error = failure.clone();
    let reveal = !options.show;
    let opening = cx.open_window(options, move |window, cx| {
        let route = window.window_handle().window_id().as_u64();
        if failure.failed() || failure.quitting() {
            // GPUI still draws a removed window once. Ruby does not know this one, so
            // nothing in it may call back.
            if let Node::Root { children, .. } = &mut root {
                children.clear();
            }
            window.remove_window();
        } else if let Err(message) = bridge().and_then(|module| {
            module
                .funcall::<_, _, magnus::Value>("dispatch_open", (route, index))
                .map_err(|e| e.to_string())
        }) {
            failure.fail(message, cx);
            window.remove_window();
        } else if reveal {
            window_features::reveal_window(window, cx, failure.clone());
        }
        cx.new(|cx| {
            let focus = cx.focus_handle();
            window.focus(&focus, cx);
            let mut view = View {
                route,
                root,
                failure,
                focus,
                gestures: Default::default(),
                services: Default::default(),
            };
            view.watch(observe, window, cx);
            view
        })
    });
    cx.spawn(async move |cx| {
        let outcome = opening.await.map(|_| ()).map_err(|e| e.to_string());
        cx.update(|cx| error.opened(outcome, cx));
    })
    .detach();
}

fn run(ruby: &Ruby, snapshots: Vec<String>) -> Result<(), Error> {
    if snapshots.is_empty() {
        return Err(Error::new(ruby.exception_arg_error(), "expected a window"));
    }
    let frames = snapshots
        .iter()
        .map(|s| parse_frame(ruby, s))
        .collect::<Result<Vec<_>, _>>()?;
    let menus = frames[0].menus.clone();
    let dock = frames[0].dock.clone();
    if frames
        .iter()
        .any(|frame| frame.window.identity != frames[0].window.identity)
    {
        return Err(Error::new(
            ruby.exception_arg_error(),
            "inconsistent app identities",
        ));
    }
    if frames
        .iter()
        .any(|frame| frame.menus != menus || frame.dock != dock)
    {
        return Err(Error::new(
            ruby.exception_arg_error(),
            "inconsistent application menus",
        ));
    }
    let failure = WindowGroup::new(frames.len());
    let result = failure.clone();
    let application = gpui_platform::application().with_quit_mode(QuitMode::Explicit);
    let inbox = open_urls::Inbox::default();
    let receiver = inbox.clone();
    application.on_open_urls(move |urls| receiver.receive(urls));
    let group = failure.clone();
    application.on_reopen(move |cx| open_urls::reopen(&group, cx));
    application.run(move |cx: &mut App| {
        inbox.start(cx, failure.clone());
        failure.watch_quit(cx);
        #[cfg(target_os = "macos")]
        quit_request::listen(failure.clone(), cx);
        failure.watch_text(cx);
        if let Some(identity) = &frames[0].window.identity {
            desktop::configure(cx, identity, failure.clone());
        }
        web_view::start(failure.clone(), cx);
        input::bind(cx);
        if let Err(message) = menu::install(menus, cx) {
            for _ in 0..frames.len() {
                failure.opened(Err(message.clone()), cx);
            }
            return;
        }
        menu::install_dock(dock, cx);
        bind_navigation(cx);
        let closed = failure.clone();
        cx.on_window_closed(move |cx, id| {
            web_view::forget(id.as_u64(), cx);
            match bridge().and_then(|module| {
                module
                    .funcall::<_, _, bool>("dispatch_close", (id.as_u64(),))
                    .map_err(|e| e.to_string())
            }) {
                Ok(resident) => closed.closed(id.as_u64(), resident, cx),
                Err(message) => closed.fail(message, cx),
            }
        })
        .detach();
        for (index, frame) in frames.into_iter().enumerate() {
            open_frame(index, frame, failure.clone(), cx);
        }
    });
    match result.take_error() {
        Some(message) => Err(Error::new(ruby.exception_runtime_error(), message)),
        None => Ok(()),
    }
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The test driver replaces the platform and registers its own delegate.
    #[cfg(all(target_os = "macos", feature = "host-windows"))]
    if let Err(message) = quit_request::install() {
        return Err(Error::new(ruby.exception_load_error(), message));
    }
    let module = ruby.define_module("GPUI")?;
    module.define_singleton_method(
        "native_debug_selectors",
        function!(event_scope::debug_selectors, 0),
    )?;
    module.define_singleton_method(
        "native_image_extensions",
        function!(image_media::extensions, 0),
    )?;
    pixel_surface::register(module)?;
    module.define_singleton_method("native_text_query", function!(text_layout::query, 3))?;
    module.define_singleton_method("native_validate_commands", function!(desktop::validate, 1))?;
    module.define_singleton_method("native_validate_update", function!(validate_update, 2))?;
    module.define_singleton_method("native_validate", function!(validate, 1))?;
    module.define_singleton_method("native_run", function!(run, 1))
}
