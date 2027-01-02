//! Shows the pages of the GTK thread as images and sends them the input of the window.
mod api;
mod engine;
mod keys;

use super::{
    Action, Answer, Ask, Config, Context, Shown, Source, View, WindowGroup, ask_navigate, deliver,
    prompt_title,
};
use crate::{NextControl, PreviousControl};
use engine::{Choice, Event, Key, Pointer, Typed};
use gpui::{
    AnyWindowHandle, App, Bounds, ClipboardItem, CursorStyle, ElementInputHandler, Entity,
    EntityInputHandler, FocusHandle, Global, KeyDownEvent, KeyUpEvent, Modifiers, MouseButton,
    MouseDownEvent, MouseMoveEvent, MouseUpEvent, PathPromptOptions, Pixels, Point, PromptLevel,
    RenderImage, ScrollDelta, ScrollEvent, Subscription, UTF16Selection, Window, anchored, canvas,
    deferred, div, point, prelude::*, px, rgb, size,
};
use image::{Frame, RgbaImage};
use keys::state;
use serde_json::{Value, json};
use std::{collections::HashMap, ops::Range, path::PathBuf, sync::Arc};

struct Pages {
    group: WindowGroup,
    open: HashMap<Key, Page>,
    sender: engine::Sender,
    last: u64,
}

impl Global for Pages {}

struct Page {
    serial: u64,
    window: AnyWindowHandle,
    screen: Entity<Screen>,
}

pub fn start(group: WindowGroup, cx: &mut App) {
    let (sender, events) = async_channel::unbounded();
    cx.set_global(Pages {
        group,
        open: HashMap::new(),
        sender,
        last: 0,
    });
    cx.spawn(async move |cx| {
        while let Ok((key, serial, event)) = events.recv().await {
            cx.update(|cx| receive(key, serial, event, cx));
        }
    })
    .detach();
}

pub fn forget(route: u64, cx: &mut App) {
    if !cx.has_global::<Pages>() {
        return;
    }
    let keys: Vec<Key> = cx
        .global::<Pages>()
        .open
        .keys()
        .filter(|(owner, _)| *owner == route)
        .copied()
        .collect();
    for key in keys {
        remove(key, cx);
    }
}

fn remove(key: Key, cx: &mut App) -> bool {
    let Some(page) = cx.global_mut::<Pages>().open.remove(&key) else {
        return false;
    };
    engine::close(key);
    page.screen.update(cx, |screen, cx| {
        screen.answer(None);
        screen.replace(None, cx);
    });
    true
}

/// The page, created on first use so cookies can be stored before anything is loaded.
fn page(
    id: u64,
    config: &Config,
    window: &mut Window,
    cx: &mut App,
) -> Result<(Key, Entity<Screen>), String> {
    let key = (window.window_handle().window_id().as_u64(), id);
    if let Some(page) = cx
        .try_global::<Pages>()
        .ok_or("the application is not running")?
        .open
        .get(&key)
    {
        return Ok((key, page.screen.clone()));
    }
    engine::start()?;
    let pages = cx.global_mut::<Pages>();
    pages.last += 1;
    let serial = pages.last;
    engine::open(key, serial, config, pages.sender.clone());
    let screen = cx.new(|cx| Screen::new(key, window, cx));
    let page = Page {
        serial,
        window: window.window_handle(),
        screen: screen.clone(),
    };
    cx.global_mut::<Pages>().open.insert(key, page);
    Ok((key, screen))
}

pub fn show(node: &Shown, window: &mut Window, cx: &mut App) -> Result<Entity<Screen>, String> {
    let (key, screen) = page(node.id.get(), &node.config, window, cx)?;
    if let Some(source) = &node.source {
        open(key, source, &screen, cx);
    }
    Ok(screen)
}

/// Frames repeat the last request, so send each revision once.
fn open(key: Key, source: &Source, screen: &Entity<Screen>, cx: &mut App) {
    if source.revision > screen.read(cx).revision {
        screen.update(cx, |screen, _| screen.revision = source.revision);
        engine::load(key, source);
    }
}

pub fn load(id: u64, config: &Config, source: &Source, window: &mut Window, cx: &mut App) {
    // When the page cannot be created, the frame that shows it says why.
    if let Ok((key, screen)) = page(id, config, window, cx) {
        open(key, source, &screen, cx);
    }
}

pub fn act(route: u64, page: u64, action: Action, cx: &mut App) {
    let key = (route, page);
    if matches!(action, Action::Close) {
        // The command runs inside an update of the window.
        cx.defer(move |cx| {
            if remove(key, cx) {
                let group = cx.global::<Pages>().group.clone();
                deliver(key, "status", &json!({}), &group, cx);
            }
        });
    } else if cx.global::<Pages>().open.contains_key(&key) {
        engine::act(key, action);
    }
}

pub fn ask(
    ticket: u64,
    id: u64,
    config: &Config,
    ask: Ask,
    window: &mut Window,
    cx: &mut Context<View>,
) {
    let (reply, answer) = async_channel::bounded(1);
    let closed = ask.refused("the page closed");
    match page(id, config, window, cx) {
        Ok((key, _)) => engine::ask(key, ask, reply),
        Err(reason) => {
            // The channel is new and has room for this one value.
            let _ = reply.try_send(ask.refused(&reason));
        }
    }
    cx.spawn(async move |view, cx| {
        let value: Value = answer.recv().await.unwrap_or(closed);
        cx.update(|cx| {
            if let Some(view) = view.upgrade() {
                view.update(cx, |view, cx| view.finish_reply(ticket, Ok(value), cx));
            }
        });
    })
    .detach();
}

fn receive(key: Key, serial: u64, event: Event, cx: &mut App) {
    let pages = cx.global::<Pages>();
    let group = pages.group.clone();
    let page = pages
        .open
        .get(&key)
        .filter(|page| page.serial == serial)
        .map(|page| (page.window, page.screen.clone()));
    // Turn questions into answers first: what returns early refuses them.
    match event {
        Event::Navigate { url, decision } => {
            let address = url.clone();
            let answer = Answer::new(move |allowed| {
                engine::answer_navigation(key, address, decision, allowed == Some(true));
            });
            if page.is_some() {
                answer.give(ask_navigate(key, url, &group, cx));
            }
        }
        Event::Dialog {
            host,
            message,
            confirm,
            dialog,
        } => {
            let answer = Answer::new(move |choice| {
                engine::answer_dialog(dialog, confirm, choice == Some(0usize));
            });
            let Some((window, _)) = page else { return };
            let answers: &[&str] = if confirm { &["OK", "Cancel"] } else { &["OK"] };
            let choice = window.update(cx, |_, window, cx| {
                window.prompt(
                    PromptLevel::Info,
                    &prompt_title(&host),
                    Some(&message),
                    answers,
                    cx,
                )
            });
            if let Ok(choice) = choice {
                cx.spawn(async move |_| {
                    if let Ok(index) = choice.await {
                        answer.give(index);
                    }
                })
                .detach();
            }
        }
        Event::Files { multiple, request } => {
            let answer = Answer::new(move |paths: Option<Vec<PathBuf>>| {
                engine::answer_files(request, paths)
            });
            if page.is_none() {
                return;
            }
            let chosen = cx.prompt_for_paths(PathPromptOptions {
                files: true,
                directories: false,
                multiple,
                prompt: None,
            });
            cx.spawn(async move |_| {
                if let Ok(Ok(Some(paths))) = chosen.await {
                    answer.give(paths);
                }
            })
            .detach();
        }
        Event::Menu {
            area,
            choices,
            menu,
        } => {
            let answer = Answer::new(move |choice| engine::answer_menu(menu, choice));
            if let Some((_, screen)) = page {
                screen.update(cx, |screen, cx| screen.open_menu(area, choices, answer, cx));
            }
        }
        Event::Status(value) if page.is_some() => deliver(key, "status", &value, &group, cx),
        Event::Load if page.is_some() => deliver(key, "load", &Value::Null, &group, cx),
        Event::Message(value) if page.is_some() => deliver(key, "message", &value, &group, cx),
        Event::Copied(text) if page.is_some() => {
            cx.write_to_clipboard(ClipboardItem::new_string(text));
        }
        event => {
            if let Some((_, screen)) = page {
                screen.update(cx, |screen, cx| screen.receive(event, cx));
            }
        }
    }
}

struct Menu {
    area: [f64; 4],
    choices: Vec<Choice>,
    marked: Option<usize>,
    answer: Answer<u32>,
}

pub struct Screen {
    key: Key,
    revision: u64,
    focus: FocusHandle,
    image: Option<Arc<RenderImage>>,
    /// Where the page was drawn last, and the size and scale WebKit knows.
    bounds: Bounds<Pixels>,
    laid_out: Option<(gpui::Size<Pixels>, f32)>,
    pointer: Pointer,
    pressed: Option<MouseButton>,
    menu: Option<Menu>,
    composing: String,
    caret: [f64; 4],
    _focus: [Subscription; 2],
}

impl Screen {
    fn new(key: Key, window: &mut Window, cx: &mut Context<Self>) -> Self {
        let focus = cx.focus_handle();
        let gained = cx.on_focus(&focus, window, |screen, _, _| {
            engine::focus(screen.key, true)
        });
        let lost = cx.on_blur(&focus, window, |screen, _, cx| {
            screen.answer(None);
            engine::focus(screen.key, false);
            cx.notify();
        });
        Self {
            key,
            revision: 0,
            focus,
            image: None,
            bounds: Bounds::default(),
            laid_out: None,
            pointer: Pointer::Arrow,
            pressed: None,
            menu: None,
            composing: String::new(),
            caret: [0.; 4],
            _focus: [gained, lost],
        }
    }

    fn receive(&mut self, event: Event, cx: &mut Context<Self>) {
        match event {
            Event::Frame(pixels) => {
                engine::drawn(self.key);
                let image = RgbaImage::from_raw(pixels.width, pixels.height, pixels.bgra)
                    .map(|image| Arc::new(RenderImage::new([Frame::new(image)])));
                if image.is_some() {
                    self.replace(image, cx);
                    cx.notify();
                }
            }
            Event::Pointer(pointer) if pointer != self.pointer => {
                self.pointer = pointer;
                cx.notify();
            }
            Event::Caret(area) => self.caret = area,
            Event::MenuClosed => {
                self.answer(None);
                cx.notify();
            }
            _ => {}
        }
    }

    /// The window keeps each image it drew until told otherwise.
    fn replace(&mut self, image: Option<Arc<RenderImage>>, cx: &mut Context<Self>) {
        if let Some(old) = std::mem::replace(&mut self.image, image) {
            cx.defer(move |cx| cx.drop_image(old, None));
        }
    }

    fn lay_out(&mut self, bounds: Bounds<Pixels>, scale: f32) {
        self.bounds = bounds;
        let layout = (bounds.size, scale);
        if self.laid_out != Some(layout)
            && bounds.size.width > px(0.)
            && bounds.size.height > px(0.)
        {
            self.laid_out = Some(layout);
            let [width, height] =
                [bounds.size.width, bounds.size.height].map(|side| f32::from(side).into());
            engine::resize(self.key, width, height, scale.into());
        }
    }

    fn local(&self, position: Point<Pixels>) -> [f64; 2] {
        let inside = position - self.bounds.origin;
        [inside.x, inside.y].map(|side| f32::from(side).into())
    }

    fn press(&mut self, event: &MouseDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        let Some(button) = button(event.button) else {
            return;
        };
        cx.stop_propagation();
        window.focus(&self.focus, cx);
        self.pressed = Some(event.button);
        engine::press(
            self.key,
            self.local(event.position),
            button,
            true,
            state(event.modifiers),
        );
        cx.notify();
    }

    fn release(&mut self, event: &MouseUpEvent, cx: &mut Context<Self>) {
        if self.pressed != Some(event.button) {
            return;
        }
        self.pressed = None;
        if let Some(button) = button(event.button) {
            engine::press(
                self.key,
                self.local(event.position),
                button,
                false,
                state(event.modifiers),
            );
        }
        cx.notify();
    }

    fn hover(&mut self, event: &MouseMoveEvent) {
        let held = self
            .pressed
            .and_then(button)
            .map_or(0, |button| 1 << (7 + button));
        engine::motion(
            self.key,
            self.local(event.position),
            state(event.modifiers) | held,
        );
    }

    fn scroll(&mut self, event: &ScrollEvent, cx: &mut Context<Self>) {
        cx.stop_propagation();
        // One step of a wheel moves a page by about this much.
        const STEP: f32 = 40.;
        let [x, y] = match event.delta {
            ScrollDelta::Pixels(delta) => [delta.x / px(STEP), delta.y / px(STEP)],
            ScrollDelta::Lines(delta) => [delta.x, delta.y],
        };
        let steps = [-f64::from(x), -f64::from(y)];
        engine::scroll(
            self.key,
            self.local(event.position),
            steps,
            state(event.modifiers),
        );
    }

    fn key_down(&mut self, event: &KeyDownEvent, cx: &mut Context<Self>) {
        cx.stop_propagation();
        let stroke = &event.keystroke;
        if self.menu.is_some() {
            return self.menu_key(&stroke.key, cx);
        }
        let Modifiers {
            control,
            alt,
            platform,
            ..
        } = stroke.modifiers;
        if engine::wayland() && control && !alt && !platform {
            match stroke.key.as_str() {
                "c" | "insert" => return engine::copy(self.key, false),
                "x" => return engine::copy(self.key, true),
                "v" => {
                    if let Some(text) = cx.read_from_clipboard().and_then(|item| item.text()) {
                        engine::paste(self.key, text);
                    }
                    return;
                }
                _ => {}
            }
        }
        match keys::typed(stroke) {
            Some((typed, code, state)) => engine::press_key(self.key, typed, code, true, state),
            // Some layouts type several characters with one key.
            None => {
                if let Some(text) = stroke.key_char.clone() {
                    engine::commit(self.key, text);
                }
            }
        }
    }

    fn key_up(&mut self, event: &KeyUpEvent, cx: &mut Context<Self>) {
        cx.stop_propagation();
        if let Some((typed, code, state)) = keys::typed(&event.keystroke) {
            engine::press_key(self.key, typed, code, false, state);
        }
    }

    fn tab(&mut self, shift: bool) {
        let state = if shift { keys::SHIFT } else { 0 };
        for down in [true, false] {
            engine::press_key(
                self.key,
                Typed::Named(keys::TAB),
                keys::TAB_CODE,
                down,
                state,
            );
        }
    }

    fn open_menu(
        &mut self,
        area: [f64; 4],
        choices: Vec<Choice>,
        answer: Answer<u32>,
        cx: &mut Context<Self>,
    ) {
        let marked = choices.iter().position(|choice| choice.selected);
        self.menu = Some(Menu {
            area,
            choices,
            marked,
            answer,
        });
        cx.notify();
    }

    fn answer(&mut self, choice: Option<usize>) {
        if let Some(menu) = self.menu.take()
            && let Some(index) = choice
        {
            menu.answer.give(index as u32);
        }
    }

    fn menu_key(&mut self, key: &str, cx: &mut Context<Self>) {
        let Some(menu) = &mut self.menu else { return };
        let usable = |index: &usize| menu.choices[*index].enabled && !menu.choices[*index].heading;
        match key {
            "down" => {
                let from = menu.marked.map_or(0, |index| index + 1);
                menu.marked = (from..menu.choices.len()).find(usable).or(menu.marked);
            }
            "up" => {
                let to = menu.marked.unwrap_or(menu.choices.len());
                menu.marked = (0..to).rev().find(usable).or(menu.marked);
            }
            "enter" | "space" => {
                let choice = menu.marked;
                self.answer(choice);
            }
            "escape" | "tab" => self.answer(None),
            _ => return,
        }
        cx.notify();
    }

    fn menu(&self, window: &Window, cx: &mut Context<Self>) -> Option<impl IntoElement + use<>> {
        let menu = self.menu.as_ref()?;
        let dark = matches!(
            window.appearance(),
            gpui::WindowAppearance::Dark | gpui::WindowAppearance::VibrantDark
        );
        let [paper, ink, faint, mark] = if dark {
            [0x2b2b2b, 0xf0f0f0, 0x909090, 0x3d5a80]
        } else {
            [0xffffff, 0x1c1c1c, 0x767676, 0xd0e2f7]
        };
        let [x, y, width, height] = menu.area.map(|side| px(side as f32));
        let choices = menu.choices.iter().enumerate().map(|(index, choice)| {
            let usable = choice.enabled && !choice.heading;
            div()
                .id(index)
                .px_2()
                .py_1()
                .when(choice.heading, |row| {
                    row.font_weight(gpui::FontWeight::BOLD)
                })
                .when(!usable, |row| row.text_color(rgb(faint)))
                .when(menu.marked == Some(index), |row| row.bg(rgb(mark)))
                .when(usable, |row| {
                    row.hover(|style| style.bg(rgb(mark))).on_mouse_down(
                        MouseButton::Left,
                        cx.listener(move |screen, _, _, cx| {
                            cx.stop_propagation();
                            screen.answer(Some(index));
                            cx.notify();
                        }),
                    )
                })
                .child(choice.label.clone())
        });
        let list = div()
            .id("gpui-web-menu")
            .occlude()
            .min_w(width)
            .max_h(px(320.))
            .overflow_y_scroll()
            .bg(rgb(paper))
            .text_color(rgb(ink))
            .text_sm()
            .border_1()
            .border_color(rgb(faint))
            .shadow_md()
            .children(choices)
            .on_mouse_down_out(cx.listener(|screen, _, _, cx| {
                screen.answer(None);
                cx.notify();
            }));
        let corner = self.bounds.origin + point(x, y + height);
        Some(deferred(
            anchored().position(corner).snap_to_window().child(list),
        ))
    }
}

fn button(button: MouseButton) -> Option<u32> {
    match button {
        MouseButton::Left => Some(1),
        MouseButton::Middle => Some(2),
        MouseButton::Right => Some(3),
        MouseButton::Navigate(_) => None,
    }
}

impl Render for Screen {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let screen = cx.entity();
        let picture = canvas(
            {
                let screen = screen.clone();
                move |bounds, window, cx| {
                    let scale = window.scale_factor();
                    screen.update(cx, |screen, _| screen.lay_out(bounds, scale));
                }
            },
            move |bounds, (), window, cx| {
                let (image, focus, pressed) = {
                    let screen = screen.read(cx);
                    (
                        screen.image.clone(),
                        screen.focus.clone(),
                        screen.pressed.is_some(),
                    )
                };
                if let Some(image) = image {
                    // A new size arrives a moment after the window changed, so keep the
                    // proportions of the last picture until then.
                    let pixels = image.size(0);
                    let scale = window.scale_factor();
                    let shape = size(pixels.width.0 as f32, pixels.height.0 as f32)
                        .map(|side| px(side / scale));
                    let place = Bounds::new(bounds.origin, shape);
                    if let Err(error) =
                        window.paint_image(bounds, place, Default::default(), image, 0, false)
                    {
                        eprintln!("GPUI web view paint failed: {error}");
                    }
                }
                window.handle_input(&focus, ElementInputHandler::new(bounds, screen.clone()), cx);
                if pressed {
                    // A selection continues outside the page.
                    window.on_mouse_event(move |event: &MouseMoveEvent, phase, _, cx| {
                        if phase.capture() && !bounds.contains(&event.position) {
                            screen.update(cx, |screen, _| screen.hover(event));
                        }
                    });
                }
            },
        )
        .size_full();
        let release =
            |screen: &mut Self, event: &MouseUpEvent, _: &mut Window, cx: &mut Context<Self>| {
                screen.release(event, cx);
            };
        let mut page = div()
            .id("gpui-web-page")
            .size_full()
            .track_focus(&self.focus)
            .cursor(match self.pointer {
                Pointer::Arrow => CursorStyle::Arrow,
                Pointer::Link => CursorStyle::PointingHand,
                Pointer::Text => CursorStyle::IBeam,
            })
            .on_mouse_move(cx.listener(|screen, event, _, _| screen.hover(event)))
            .on_scroll(cx.listener(|screen, event, _, cx| screen.scroll(event, cx)))
            .on_key_down(cx.listener(|screen, event, _, cx| screen.key_down(event, cx)))
            .on_key_up(cx.listener(|screen, event, _, cx| screen.key_up(event, cx)))
            .on_action(cx.listener(|screen, _: &NextControl, _, _| screen.tab(false)))
            .on_action(cx.listener(|screen, _: &PreviousControl, _, _| screen.tab(true)));
        for button in [MouseButton::Left, MouseButton::Middle, MouseButton::Right] {
            page = page
                .on_mouse_down(
                    button,
                    cx.listener(|screen, event, window, cx| screen.press(event, window, cx)),
                )
                .on_mouse_up(button, cx.listener(release))
                .on_mouse_up_out(button, cx.listener(release));
        }
        page.child(picture).children(self.menu(window, cx))
    }
}

/// The page keeps its text to itself, so an input method sees only what it composes.
impl EntityInputHandler for Screen {
    fn text_for_range(
        &mut self,
        _: Range<usize>,
        _: &mut Option<Range<usize>>,
        _: &mut Window,
        _: &mut Context<Self>,
    ) -> Option<String> {
        None
    }

    fn selected_text_range(
        &mut self,
        _: bool,
        _: &mut Window,
        _: &mut Context<Self>,
    ) -> Option<UTF16Selection> {
        let end = self.composing.encode_utf16().count();
        Some(UTF16Selection {
            range: end..end,
            reversed: false,
        })
    }

    fn marked_text_range(&self, _: &mut Window, _: &mut Context<Self>) -> Option<Range<usize>> {
        (!self.composing.is_empty()).then(|| 0..self.composing.encode_utf16().count())
    }

    fn unmark_text(&mut self, _: &mut Window, _: &mut Context<Self>) {
        let text = std::mem::take(&mut self.composing);
        if !text.is_empty() {
            engine::commit(self.key, text);
        }
    }

    fn replace_text_in_range(
        &mut self,
        _: Option<Range<usize>>,
        text: &str,
        _: &mut Window,
        _: &mut Context<Self>,
    ) {
        self.composing.clear();
        if text.is_empty() {
            engine::compose(self.key, String::new());
        } else {
            engine::commit(self.key, text.into());
        }
    }

    fn replace_and_mark_text_in_range(
        &mut self,
        _: Option<Range<usize>>,
        text: &str,
        _: Option<Range<usize>>,
        _: &mut Window,
        _: &mut Context<Self>,
    ) {
        self.composing = text.into();
        engine::compose(self.key, text.into());
    }

    fn bounds_for_range(
        &mut self,
        _: Range<usize>,
        element: Bounds<Pixels>,
        _: &mut Window,
        _: &mut Context<Self>,
    ) -> Option<Bounds<Pixels>> {
        let [x, y, width, height] = self.caret.map(|side| px(side as f32));
        Some(Bounds::new(
            element.origin + point(x, y),
            size(width, height),
        ))
    }

    fn character_index_for_point(
        &mut self,
        _: Point<Pixels>,
        _: &mut Window,
        _: &mut Context<Self>,
    ) -> Option<usize> {
        None
    }
}
