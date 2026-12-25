// Compile the production bridge with GPUI's in-memory platform. This test crate
// intentionally does not depend on the OS platform implementation.
include!("../../ext/gpui/src/lib.rs");

mod gpui_platform {
    pub fn application() -> gpui::Application {
        panic!("OS application initialization forbidden in the test driver")
    }
}

fn simulate(ruby: &Ruby, snapshots: Vec<String>) -> Result<(), Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let mut app = gpui::TestAppContext::single();
    app.skip_drawing();
    // Leave startup pending: this harness must never call the host loop's stop().
    let group = WindowGroup::new(1);
    let mut handles = Vec::new();
    for (index, snapshot) in snapshots.iter().enumerate() {
        let frame = parse_frame(ruby, snapshot)?;
        if index == 0
            && let Some(identity) = &frame.window.identity
        {
            app.update(|cx| desktop::configure(cx, identity, group.clone()));
        }
        let handle = app.add_window(|window, cx| {
            let focus = cx.focus_handle();
            window.focus(&focus, cx);
            View {
                route: window.window_handle().window_id().as_u64(),
                root: frame.root,
                failure: group.clone(),
                focus,
                gestures: Default::default(),
                services: Default::default(),
            }
        });
        let route = handle.window_id().as_u64();
        bridge()
            .map_err(error)?
            .funcall::<_, _, magnus::Value>("dispatch_open", (route, index))?;
        handle
            .update(&mut app, |view, window, cx| {
                view.watch(frame.window.observe, window, cx)
            })
            .map_err(|e| error(e.to_string()))?;
        if frame.window.observe.size {
            for _ in 0..2 {
                app.simulate_window_resize(handle.into(), size(px(435.), px(278.)));
                app.run_until_parked();
                if let Some(message) = group.take_error() {
                    return Err(error(message));
                }
            }
        }
        handles.push(handle);
    }
    app.update(|cx| tick(cx, &group)).map_err(error)?;
    if app.did_prompt_for_paths() {
        app.simulate_path_prompt_response(|options| {
            options
                .multiple
                .then(|| vec!["/mock/一".into(), "/mock/two".into()])
        });
    }
    if app.did_prompt_for_new_path() {
        app.simulate_new_path_selection(|dir| Some(dir.join("new.rb")));
    }
    if app.has_pending_prompt() {
        app.simulate_prompt_answer("OK");
    }
    for item in app.delivered_system_notifications() {
        app.simulate_system_notification_response(SystemNotificationResponse {
            tag: item.tag,
            action_id: item.actions.first().map(|action| action.id.clone()),
        });
    }
    app.run_until_parked();
    if !group.failed() {
        app.update(|cx| tick(cx, &group)).map_err(error)?;
    }
    for handle in handles.into_iter().rev() {
        handle
            .update(&mut app, |view, window, cx| {
                if let Node::Root { children, .. } = &view.root
                    && let Some(Node::FileDrop { id, .. }) = children.first()
                {
                    let result = desktop::receive_files(view, *id, &["/mock/dropped.txt".into()]);
                    view.apply_result(result, window, cx);
                }
                // Tick and drop callbacks may have replaced the original button.
                // Simulate a fresh activation using the post-update event token.
                if let Node::Root { children, .. } = &view.root
                    && let Some(id) = children.iter().find_map(|node| match node {
                        Node::Button { id, .. } => Some(*id),
                        _ => None,
                    })
                {
                    view.activate(id, window, cx);
                } else if !view.failure.failed() {
                    view.failure.fail("missing activation target".into(), cx);
                }
            })
            .map_err(|e| error(e.to_string()))?;
    }
    match group.take_error() {
        Some(message) => Err(error(message)),
        None => Ok(()),
    }
}

fn input_window(
    ruby: &Ruby,
    snapshots: Vec<String>,
) -> Result<(TestAppContext, AnyWindowHandle, WindowGroup), Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let [snapshot] = snapshots.as_slice() else {
        return Err(error("expected one window".into()));
    };
    let frame = parse_frame(ruby, snapshot)?;
    let mut app = boxed_app();
    app.update(bind_navigation);
    app.update(input::bind);
    // Keep startup pending: this in-memory app must never stop the host loop.
    let group = WindowGroup::new(1);
    let mut opened = Ok(());
    let handle = app.add_window(|window, cx| {
        let focus = cx.focus_handle();
        window.focus(&focus, cx);
        let route = window.window_handle().window_id().as_u64();
        // Virtual lists request rows during the first paint, before add_window returns.
        opened = bridge().and_then(|module| {
            module
                .funcall::<_, _, magnus::Value>("dispatch_open", (route, 0usize))
                .map(drop)
                .map_err(|e| e.to_string())
        });
        View {
            route,
            root: frame.root,
            failure: group.clone(),
            focus,
            gestures: Default::default(),
            services: Default::default(),
        }
    });
    opened.map_err(error)?;
    Ok((app, handle.into(), group))
}

// GPUI's no-op text system gives every glyph an empty raster, so no label ever
// reaches the scene. Keep its fixed-width layout and give each glyph a small box.
// It has a glyph for everything, so report the last code point as missing.
struct BoxedGlyphs(
    NoopTextSystem,
    std::sync::Mutex<Option<std::sync::Arc<dyn gpui::MissingGlyphSink>>>,
    std::sync::atomic::AtomicBool,
);

/// Fonts asked for ahead of use.
static WARMED: std::sync::Mutex<Vec<usize>> = std::sync::Mutex::new(Vec::new());

impl PlatformTextSystem for BoxedGlyphs {
    fn prewarm_fonts(&self, fonts: &[FontId]) {
        let ids = fonts.iter().map(|font| font.0);
        WARMED.lock().expect("warm fonts").extend(ids);
    }

    fn add_fonts(&self, fonts: Vec<std::borrow::Cow<'static, [u8]>>) -> gpui::Result<()> {
        self.2.store(true, std::sync::atomic::Ordering::Relaxed);
        self.0.add_fonts(fonts)
    }

    fn set_missing_glyph_sink(&self, sink: Option<std::sync::Arc<dyn gpui::MissingGlyphSink>>) {
        *self.1.lock().expect("glyph sink") = sink;
    }

    fn all_font_names(&self) -> Vec<String> {
        let loaded = self.2.load(std::sync::atomic::Ordering::Relaxed);
        let mut names = vec!["Base".to_owned()];
        names.extend(loaded.then(|| "Loaded".to_owned()));
        names
    }

    fn font_id(&self, font: &Font) -> gpui::Result<FontId> {
        if font.family.as_ref() == "Absent" {
            return Err(std::io::Error::other("no such family").into());
        }
        // GPUI's first fallback and its real name share one face, as on a real system.
        if matches!(font.family.as_ref(), ".ZedMono" | "Lilex") && font.weight == FontWeight::NORMAL
        {
            return Ok(FontId(90));
        }
        if matches!(font.family.as_ref(), "NanumGothic" | "나눔고딕") {
            return Ok(FontId(91));
        }
        // A loaded font draws narrower boxes than the fallback used before it.
        if font.family.as_ref() == "Loaded" {
            if !self.2.load(std::sync::atomic::Ordering::Relaxed) {
                return Err(std::io::Error::other("not loaded yet").into());
            }
            return Ok(FontId(300));
        }
        // Give each weight and slant its own id, so a glyph's box can show them.
        if font.weight == FontWeight::NORMAL && font.style == FontStyle::Normal {
            return self.0.font_id(font);
        }
        let slant = match font.style {
            FontStyle::Normal => 0,
            FontStyle::Italic => 1000,
            FontStyle::Oblique => 2000,
        };
        Ok(FontId(slant + font.weight.0 as usize))
    }

    fn font_metrics(&self, font: FontId) -> FontMetrics {
        self.0.font_metrics(font)
    }

    fn typographic_bounds(&self, font: FontId, glyph: GlyphId) -> gpui::Result<Bounds<f32>> {
        self.0.typographic_bounds(font, glyph)
    }

    fn advance(&self, font: FontId, glyph: GlyphId) -> gpui::Result<Size<f32>> {
        self.0.advance(font, glyph)
    }

    fn glyph_for_char(&self, font: FontId, ch: char) -> Option<GlyphId> {
        self.0.glyph_for_char(font, ch)
    }

    fn glyph_raster_bounds(&self, glyph: &RenderGlyphParams) -> gpui::Result<Bounds<DevicePixels>> {
        // Reach below the baseline like g, p and y do.
        let em = f32::from(glyph.font_size) * glyph.scale_factor;
        let part = |ratio: f32| DevicePixels((em * ratio).round() as i32);
        let width = match glyph.font_id.0 {
            styled @ 100.. => styled as f32 / 1000.,
            _ => 0.5,
        };
        Ok(Bounds::new(
            point(DevicePixels(0), part(-0.75)),
            size(part(width), part(0.95)),
        ))
    }

    fn rasterize_glyph(
        &self,
        _: &RenderGlyphParams,
        bounds: Bounds<DevicePixels>,
    ) -> gpui::Result<(Size<DevicePixels>, Vec<u8>)> {
        let area = bounds.size.width.0 * bounds.size.height.0;
        Ok((bounds.size, vec![u8::MAX; area as usize]))
    }

    fn layout_line(&self, text: &str, font_size: Pixels, runs: &[FontRun]) -> LineLayout {
        if text.contains(char::MAX)
            && let Some(sink) = self.1.lock().expect("glyph sink").as_ref()
        {
            sink.report(vec![gpui::MissingGlyph::new(
                char::MAX.to_string().into(),
                gpui::FallbackFontClass::Proportional,
            )]);
        }
        let mut line = self.0.layout_line(text, font_size, runs);
        // The no-op system shapes one run and forgets its font.
        if let (Some(shaped), Some(first)) = (line.runs.first_mut(), runs.first()) {
            shaped.font_id = first.font_id;
        }
        line
    }

    fn recommended_rendering_mode(&self, font: FontId, font_size: Pixels) -> TextRenderingMode {
        self.0.recommended_rendering_mode(font, font_size)
    }
}

fn test_draw_windows(
    ruby: &Ruby,
    snapshots: Vec<String>,
    wait_images: bool,
) -> Result<String, Error> {
    draw_windows(
        ruby,
        TestAppContext::single(),
        snapshots,
        wait_images,
        false,
    )
}

// Separate from test_draw_windows so glyphs cannot satisfy its SVG mask counts.
fn test_draw_labels(ruby: &Ruby, snapshots: Vec<String>) -> Result<String, Error> {
    draw_windows(ruby, boxed_app(), snapshots, false, true)
}

fn boxed_app() -> TestAppContext {
    TestAppContext::build_with_text_system(
        TestDispatcher::new(0),
        None,
        std::sync::Arc::new(BoxedGlyphs(
            NoopTextSystem,
            Default::default(),
            Default::default(),
        )),
    )
}

fn pictures(scene: &Scene) -> Vec<serde_json::Value> {
    let edges = |b: Bounds<ScaledPixels>| {
        [b.origin.x, b.origin.y, b.size.width, b.size.height].map(|v| v.0)
    };
    scene
        .polychrome_sprites
        .iter()
        .map(|s| {
            serde_json::json!({
                "box": edges(s.bounds),
                "clip": edges(s.content_mask.bounds),
                "radius": s.corner_radii.top_left.0,
                "grayscale": s.grayscale == true.into()
            })
        })
        .collect()
}

fn glyphs(scene: &Scene) -> Vec<serde_json::Value> {
    let edges = |b: Bounds<ScaledPixels>| {
        [b.origin.x, b.origin.y, b.size.width, b.size.height].map(|v| v.0)
    };
    scene
        .monochrome_sprites
        .iter()
        .map(|s| {
            serde_json::json!({
                "box": edges(s.bounds),
                "clip": edges(s.content_mask.bounds),
                "alpha": s.color.a,
                "transform": [
                    s.transformation.rotation_scale[0][0],
                    s.transformation.rotation_scale[0][1],
                    s.transformation.rotation_scale[1][0],
                    s.transformation.rotation_scale[1][1],
                    s.transformation.translation[0],
                    s.transformation.translation[1]
                ]
            })
        })
        .collect()
}

fn boxes(scene: &Scene) -> Vec<serde_json::Value> {
    let edges = |b: Bounds<ScaledPixels>| {
        [b.origin.x, b.origin.y, b.size.width, b.size.height].map(|v| v.0)
    };
    scene
        .quads
        .iter()
        .map(|q| {
            let sides = q.border_widths;
            let border = [sides.top, sides.right, sides.bottom, sides.left].map(|v| v.0);
            serde_json::json!({
                "box": edges(q.bounds),
                "order": q.order,
                "border": border,
                "border_alpha": q.border_color.a,
                "dashed": q.border_style == BorderStyle::Dashed
            })
        })
        .collect()
}

fn lines(scene: &Scene) -> Vec<serde_json::Value> {
    let edges = |b: Bounds<ScaledPixels>| {
        [b.origin.x, b.origin.y, b.size.width, b.size.height].map(|v| v.0)
    };
    scene
        .underlines
        .iter()
        .map(|u| {
            serde_json::json!({
                "box": edges(u.bounds),
                "order": u.order,
                "thickness": u.thickness.0,
                "wavy": u.wavy == true.into(),
                "color": [u.color.h, u.color.s, u.color.l],
                "alpha": u.color.a
            })
        })
        .collect()
}

// Open windows at screen places, the last in front, and send [kind, x, y] steps to the first
// one, as the system does while a button is held. Returns the glyphs it shows
// after each step, before and after another draw.
fn test_window_drag(
    ruby: &Ruby,
    snapshots: Vec<String>,
    places: String,
    steps: String,
) -> Result<String, Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let steps: Vec<(String, f32, f32)> =
        serde_json::from_str(&steps).map_err(|e| error(e.to_string()))?;
    let places: Vec<(f32, f32)> =
        serde_json::from_str(&places).map_err(|e| error(e.to_string()))?;
    let mut app = boxed_app();
    app.update(bind_navigation);
    let mut group = WindowGroup::new(snapshots.len());
    group.drag.stack = |cx| {
        let mut windows = cx.windows();
        windows.sort_by_key(|window| std::cmp::Reverse(window.window_id().as_u64()));
        Some(windows)
    };
    let mut handles = Vec::new();
    for (index, snapshot) in snapshots.iter().enumerate() {
        let frame = parse_frame(ruby, snapshot)?;
        let group = group.clone();
        let place = Bounds::new(
            point(px(places[index].0), px(places[index].1)),
            size(px(200.), px(100.)),
        );
        let options = WindowOptions {
            window_bounds: Some(WindowBounds::Windowed(place)),
            ..Default::default()
        };
        let opening = app.update(|cx| {
            cx.open_window(options, move |window, cx| {
                let route = window.window_handle().window_id().as_u64();
                let _ = bridge().and_then(|module| {
                    module
                        .funcall::<_, _, magnus::Value>("dispatch_open", (route, index))
                        .map(drop)
                        .map_err(|e| e.to_string())
                });
                let focus = cx.focus_handle();
                cx.new(|_| View {
                    route,
                    root: frame.root,
                    failure: group,
                    focus,
                    gestures: Default::default(),
                    services: Default::default(),
                })
            })
        });
        let handle = app
            .foreground_executor()
            .block_test(opening)
            .map_err(|e| error(e.to_string()))?;
        handles.push(AnyWindowHandle::from(handle));
    }
    app.run_until_parked();
    let mut drawn = Vec::new();
    for (kind, x, y) in steps {
        let position = point(px(x), px(y));
        let (button, modifiers) = (MouseButton::Left, Modifiers::default());
        let event = match kind.as_str() {
            "down" | "right" => PlatformInput::MouseDown(MouseDownEvent {
                position,
                button: if kind == "right" {
                    MouseButton::Right
                } else {
                    button
                },
                modifiers,
                click_count: 1,
                first_mouse: false,
            }),
            "move" => PlatformInput::MouseMove(MouseMoveEvent {
                position,
                pressed_button: Some(button),
                modifiers,
            }),
            "up" => PlatformInput::MouseUp(MouseUpEvent {
                position,
                button,
                modifiers,
                click_count: 1,
            }),
            other => return Err(error(format!("unknown step {other}"))),
        };
        send_mouse(ruby, &mut app, handles[0], &group, [event])?;
        app.run_until_parked();
        let shown = app
            .update_window(handles[0], |_, window, cx| {
                let shown = glyphs(window.rendered_scene());
                window.draw(cx).clear(cx);
                [shown, glyphs(window.rendered_scene())]
            })
            .map_err(|e| error(e.to_string()))?;
        drawn.push(shown);
        for handle in &handles {
            app.update_window(*handle, |_, window, cx| window.draw(cx).clear(cx))
                .map_err(|e| error(e.to_string()))?;
        }
        if let Some(message) = group.take_error() {
            return Err(error(message));
        }
    }
    Ok(serde_json::json!(drawn).to_string())
}

// Play [kind, button, x, y] steps and record what is painted after each one.
fn test_mouse_trace(ruby: &Ruby, snapshots: Vec<String>, steps: String) -> Result<String, Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let steps: Vec<(String, String, f32, f32)> =
        serde_json::from_str(&steps).map_err(|e| error(e.to_string()))?;
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    let mut trace = Vec::with_capacity(steps.len());
    for (kind, button, x, y) in steps {
        let position = point(px(x), px(y));
        let button = match button.as_str() {
            "left" => MouseButton::Left,
            "right" => MouseButton::Right,
            other => return Err(error(format!("unknown button {other}"))),
        };
        let modifiers = Modifiers::default();
        let event = match kind.as_str() {
            "down" => PlatformInput::MouseDown(MouseDownEvent {
                position,
                button,
                modifiers,
                click_count: 1,
                first_mouse: false,
            }),
            "double" => PlatformInput::MouseDown(MouseDownEvent {
                position,
                button,
                modifiers,
                click_count: 2,
                first_mouse: true,
            }),
            "scroll end" => PlatformInput::Scroll(ScrollEvent {
                position,
                delta: ScrollDelta::Pixels(point(px(0.), px(4.))),
                modifiers,
                touch_phase: TouchPhase::Ended,
                ..Default::default()
            }),
            "up" => PlatformInput::MouseUp(MouseUpEvent {
                position,
                button,
                modifiers,
                click_count: 1,
            }),
            "shift double up" => PlatformInput::MouseUp(MouseUpEvent {
                position,
                button,
                modifiers: Modifiers {
                    shift: true,
                    ..Default::default()
                },
                click_count: 2,
            }),
            "move" => PlatformInput::MouseMove(MouseMoveEvent {
                position,
                pressed_button: Some(button),
                modifiers,
            }),
            "hover" => PlatformInput::MouseMove(MouseMoveEvent {
                position,
                pressed_button: None,
                modifiers,
            }),
            other => return Err(error(format!("unknown step {other}"))),
        };
        send_mouse(ruby, &mut app, handle, &group, [event])?;
        app.executor()
            .advance_clock(std::time::Duration::from_millis(50));
        app.run_until_parked();
        let painted = app
            .update_window(handle, |_, window, cx| {
                window.simulate_next_frame(cx);
                window.draw(cx).clear(cx);
                let scene = window.rendered_scene();
                serde_json::json!({
                    "fills": scene.quads.iter().map(|q| &q.background).collect::<Vec<_>>(),
                    "glyphs": glyphs(scene),
                    // An image decoded again gets a new tile.
                    "tiles": scene.polychrome_sprites.iter().map(|s| s.tile.tile_id.0).collect::<Vec<_>>()
                })
            })
            .map_err(|e| error(e.to_string()))?;
        if let Some(message) = group.take_error() {
            return Err(error(message));
        }
        trace.push(painted);
    }
    Ok(serde_json::Value::Array(trace).to_string())
}

fn draw_windows(
    ruby: &Ruby,
    mut app: TestAppContext,
    snapshots: Vec<String>,
    wait_images: bool,
    detail: bool,
) -> Result<String, Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    app.update(bind_navigation);
    app.update(input::bind);
    let group = WindowGroup::new(snapshots.len());
    let mut scenes = Vec::with_capacity(snapshots.len());
    for (index, snapshot) in snapshots.iter().enumerate() {
        let frame = parse_frame(ruby, snapshot)?;
        let [width, height] = frame.window.size.unwrap_or([800, 600]);
        let mut opened = Ok(());
        let handle = app.open_window(size(px(width.into()), px(height.into())), |window, cx| {
            let focus = cx.focus_handle();
            window.focus(&focus, cx);
            let route = window.window_handle().window_id().as_u64();
            opened = bridge().and_then(|module| {
                module
                    .funcall::<_, _, magnus::Value>("dispatch_open", (route, index))
                    .map(drop)
                    .map_err(|e| e.to_string())
            });
            View {
                route,
                root: frame.root,
                failure: group.clone(),
                focus,
                gestures: Default::default(),
                services: Default::default(),
            }
        });
        opened.map_err(error)?;
        if wait_images {
            // The first pass requests decoding. Drain only these windows' work;
            // an animation-only app might continuously request another frame.
            app.update_window(handle.into(), |_, window, cx| window.draw(cx).clear(cx))
                .map_err(|e| error(e.to_string()))?;
            app.run_until_parked();
        }
        // Record GPUI paint primitives, not just JSON nodes or opened windows.
        let scene = app
            .update_window(handle.into(), |_, window, cx| {
                window.draw(cx).clear(cx);
                let scene = window.rendered_scene();
                let mut counts = serde_json::json!({
                    "quads": scene.quads.len(),
                    "paths": scene.paths.len(),
                    "shadows": scene.shadows.len(),
                    "underlines": scene.underlines.len(),
                    "mask_sprites": scene.monochrome_sprites.len() + scene.subpixel_sprites.len(),
                    "color_sprites": scene.polychrome_sprites.len(),
                    "surfaces": scene.surfaces.len(),
                    "native_views": scene.native_views.len()
                });
                if detail {
                    counts["glyphs"] = glyphs(scene).into();
                    counts["boxes"] = boxes(scene).into();
                    counts["lines"] = lines(scene).into();
                    counts["pictures"] = pictures(scene).into();
                    counts["outlines"] = scene
                        .paths
                        .iter()
                        .map(|path| format!("{path:?}"))
                        .collect::<Vec<_>>()
                        .into();
                }
                counts
            })
            .map_err(|e| error(e.to_string()))?;
        if let Some(message) = group.take_error() {
            return Err(error(message));
        }
        scenes.push(scene);
    }
    Ok(serde_json::Value::Array(scenes).to_string())
}

fn test_resize_bounds(ruby: &Ruby, snapshots: Vec<String>) -> Result<(i32, i32), Error> {
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    app.update(|cx| tick(cx, &group)).map_err(error)?;
    if let Some(message) = group.take_error() {
        return Err(error(message));
    }
    app.update_window(handle, |_, window, _| {
        let bounds = window.bounds().size;
        (
            f32::from(bounds.width) as i32,
            f32::from(bounds.height) as i32,
        )
    })
    .map_err(|e| error(e.to_string()))
}

fn test_window_options(ruby: &Ruby, snapshot: String) -> Result<String, Error> {
    let app = TestAppContext::single();
    // Every test application makes up a new display, so a test names it with this uuid.
    let display = app.update(|cx| cx.displays()[0].uuid().map(|id| id.to_string()));
    let display = display.map_err(|e| Error::new(ruby.exception_runtime_error(), e.to_string()))?;
    let snapshot = snapshot.replace("ffffffff-ffff-ffff-ffff-ffffffffffff", &display);
    let features = parse_frame(ruby, &snapshot)?.window.features;
    let mut options = WindowOptions {
        titlebar: Some(TitlebarOptions::default()),
        ..Default::default()
    };
    app.update(|cx| features.expect("test features").apply(&mut options, cx))
        .map_err(|message| Error::new(ruby.exception_runtime_error(), message))?;
    let millis = |interval: Option<std::time::Duration>| interval.map(|time| time.as_millis());
    let lights = options.titlebar.and_then(|bar| bar.traffic_light_position);
    Ok(serde_json::json!({
        "tab_group": options.tabbing_identifier,
        "display": options.display_id.is_some(),
        "maximized": matches!(options.window_bounds, Some(WindowBounds::Maximized(_))),
        "display_p3": options.use_display_p3,
        "lights": lights.map(|at| [f32::from(at.x), f32::from(at.y)]),
        "inactive": millis(options.inactive_frame_interval),
        "low_power": millis(options.low_power_frame_interval),
        "thermal": millis(options.thermal_frame_interval),
    })
    .to_string())
}

/// Load [hex, opacity] pairs as canvases do. An empty string starts another draw.
fn test_canvas_images(
    requests: Vec<(String, f64)>,
    painting: bool,
) -> Vec<Option<(usize, Vec<u8>)>> {
    // Images stay alive until the end, so their addresses stay distinct.
    let mut images = Vec::new();
    for (hex, opacity) in requests {
        if hex.is_empty() {
            canvas_image::begin_draw();
        } else {
            let load = || canvas_image::load(&hex, opacity as f32);
            images.push(if painting {
                canvas_image::painting(load)
            } else {
                load()
            });
        }
    }
    images
        .iter()
        .map(|image| {
            let image = image.as_ref()?;
            let pixel = image.as_bytes(0)?.get(..4)?.to_vec();
            Some((std::sync::Arc::as_ptr(image) as usize, pixel))
        })
        .collect()
}

/// The GPUI style one wire style produces, as GPUI itself serializes it.
fn test_style(ruby: &Ruby, json: String) -> Result<String, Error> {
    let error = |message: String| Error::new(ruby.exception_arg_error(), message);
    let style: Appearance = serde_json::from_str(&json).map_err(|e| error(e.to_string()))?;
    let layout = style.apply_layout(div().flex().flex_col());
    let mut element = style.details.direct(layout);
    serde_json::to_string(element.style()).map_err(|e| error(e.to_string()))
}

fn test_credential_reply(username: String, secret: String) -> String {
    let secret = image_provider::decode_hex(&secret).expect("test secret");
    desktop::credential_reply(Ok::<_, String>(Some((username, secret)))).to_string()
}

/// A window Ruby does not know, showing text in a font that is loaded later.
struct Bystander;

impl Render for Bystander {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div().font_family("Loaded").text_size(px(20.)).child("x")
    }
}

fn first_glyph(window: &Window) -> serde_json::Value {
    glyphs(window.rendered_scene())
        .first()
        .map_or(serde_json::Value::Null, |glyph| glyph["box"][2].clone())
}

// Send AppKit's question to a delegate class of the name GPUI uses, which this crate does not link.
#[cfg(target_os = "macos")]
fn system_quit(group: &WindowGroup, window: &mut gpui::VisualTestContext) -> Result<usize, String> {
    use objc2::{
        class, msg_send,
        rc::Retained,
        runtime::{AnyClass, AnyObject, ClassBuilder},
    };
    let name = c"GPUIApplicationDelegate";
    if AnyClass::get(name).is_none() {
        ClassBuilder::new(name, class!(NSObject))
            .ok_or("no delegate class")?
            .register();
    }
    quit_request::install()?;
    window
        .cx
        .update(|cx| quit_request::listen(group.clone(), cx));
    let class = AnyClass::get(name).ok_or("no delegate class")?;
    // SAFETY: the class inherits new from NSObject, and install added the method.
    unsafe {
        let delegate: Retained<AnyObject> = msg_send![class, new];
        let sender: *const AnyObject = std::ptr::null();
        Ok(msg_send![&*delegate, applicationShouldTerminate: sender])
    }
}

fn test_document_window(
    ruby: &Ruby,
    snapshots: Vec<String>,
    steps: String,
) -> Result<String, Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let steps: Vec<String> = serde_json::from_str(&steps).map_err(|e| error(e.to_string()))?;
    let frame = parse_frame(ruby, snapshots.first().map_or("", String::as_str))?;
    let settings = frame.window;
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    let view = handle.downcast::<View>().expect("test view");
    view.update(&mut app, |view, window, cx| {
        view.watch(settings.observe, window, cx)
    })
    .map_err(|e| error(e.to_string()))?;
    // The application installs its menus before any window opens.
    app.update(|cx| menu::install(frame.menus, cx))
        .map_err(error)?;
    app.update(|cx| menu::install_dock(frame.dock, cx));
    app.update(|cx| tick(cx, &group)).map_err(error)?;
    // macOS delivers launch URLs before the application context exists.
    let inbox = open_urls::Inbox::default();
    inbox.receive(vec!["app://early".into()]);
    app.update(|cx| inbox.start(cx, group.clone()));
    app.update(|cx| group.watch_quit(cx));
    app.update(|cx| group.watch_text(cx));
    let mut window = gpui::VisualTestContext::from_window(handle, &app);
    let mut trace: Vec<serde_json::Value> = Vec::new();
    let mut bystander: Option<AnyWindowHandle> = None;
    for step in steps {
        match step.as_str() {
            "close" => trace.push(window.simulate_close().into()),
            "path" => trace.push(serde_json::json!(window.document_path())),
            "opened" => trace.push(serde_json::json!(window.opened_path())),
            "open" => trace.push((!window.windows().is_empty()).into()),
            // What the last frame painted, without asking for a new one.
            "glyph" => trace.push(window.update(|window, _| first_glyph(window))),
            "bystander" => bystander = Some(window.cx.add_window(|_, _| Bystander).into()),
            "bystander glyph" => {
                let other: AnyWindowHandle =
                    bystander.ok_or_else(|| error("no bystander".into()))?;
                trace.push(
                    window
                        .cx
                        .update_window(other, |_, window, _| first_glyph(window))
                        .map_err(|e| error(e.to_string()))?,
                );
            }
            "activate" => window.update(|window, _| window.activate_window()),
            "deactivate" => window.deactivate_window(),
            "cover" => window.simulate_visibility_change(gpui::WindowVisibility::Hidden),
            "uncover" => window.simulate_visibility_change(gpui::WindowVisibility::Visible),
            "point" => window.simulate_mouse_move(
                point(px(7.), px(9.)),
                None,
                Modifiers {
                    alt: true,
                    ..Default::default()
                },
            ),
            step if step.starts_with("dock ") => window
                .cx
                .update(|cx| cx.dispatch_action(&menu::Invoke::new(&step[5..]))),
            "preview" => trace.push(serde_json::json!(
                window.previewed_file().map(|(path, _)| path)
            )),
            "url" => inbox.receive(vec!["app://late".into()]),
            "menus" => {
                let menus = window.cx.update(|cx| cx.get_menus()).unwrap_or_default();
                let items = menus.iter().flat_map(|menu| &menu.items);
                trace.push(
                    items
                        .filter_map(|item| match item {
                            OwnedMenuItem::Action {
                                name,
                                checked,
                                os_action,
                                ..
                            } => {
                                let role = os_action.map(|role| match role {
                                    OsAction::Cut => "cut",
                                    OsAction::Copy => "copy",
                                    OsAction::Paste => "paste",
                                    OsAction::SelectAll => "select_all",
                                    OsAction::Undo => "undo",
                                    OsAction::Redo => "redo",
                                });
                                Some(serde_json::json!([name, checked, role]))
                            }
                            _ => None,
                        })
                        .collect(),
                );
            }
            // macOS shows the first binding of an item's action as its shortcut.
            "menu keys" => {
                let menus = window.cx.update(|cx| cx.get_menus()).unwrap_or_default();
                let keymap = window.cx.update(|cx| cx.key_bindings());
                let keymap = keymap.borrow();
                let items = menus.iter().flat_map(|menu| &menu.items);
                trace.push(
                    items
                        .filter_map(|item| match item {
                            OwnedMenuItem::Action { action, .. } => {
                                keymap.bindings_for_action(action.as_ref()).next()
                            }
                            _ => None,
                        })
                        .map(|binding| binding.keystrokes()[0].modifiers().platform)
                        .collect(),
                );
            }
            step if step.starts_with("menu ") => {
                let menus = window.cx.update(|cx| cx.get_menus()).unwrap_or_default();
                let action =
                    menus
                        .iter()
                        .flat_map(|menu| &menu.items)
                        .find_map(|item| match item {
                            OwnedMenuItem::Action { name, action, .. } if *name == step[5..] => {
                                Some(action.boxed_clone())
                            }
                            _ => None,
                        });
                let action = action.ok_or_else(|| error(format!("no menu item {step}")))?;
                window.update(|window, cx| window.dispatch_action(action, cx));
                window.run_until_parked();
            }
            "reopen" => window.cx.update(|cx| open_urls::reopen(&group, cx)),
            "quit" => window.cx.quit(),
            #[cfg(target_os = "macos")]
            "system quit" => trace.push(system_quit(&group, &mut window).map_err(error)?.into()),
            "ask quit" => trace.push(quit_request::allowed(&group, &window.cx.to_async()).into()),
            step if step.starts_with("keys ") => window.simulate_keystrokes(&step[5..]),
            // Buttons click when the key comes up.
            step if step.starts_with("press ") => {
                window.simulate_keystrokes(&step[6..]);
                let os = window.cx.read(|cx| cx.platform_info().os);
                let keystroke =
                    Keystroke::parse_with_os(&step[6..], os).map_err(|e| error(e.to_string()))?;
                window.simulate_event(KeyUpEvent { keystroke });
            }
            // Finish the startup this driver keeps pending, so a quit can close the window.
            // Nothing here observes closed windows, so the host loop is never stopped.
            "settle" => window.cx.update(|cx| group.opened(Ok(()), cx)),
            step if step.starts_with("elsewhere ") => window
                .cx
                .add_empty_window()
                .simulate_keystrokes(&step[10..]),
            step if step.starts_with("answer ") => window.simulate_prompt_answer(&step[7..]),
            "hold fn" => window.simulate_modifiers_change(Modifiers {
                function: true,
                ..Default::default()
            }),
            "refuse awake" => window.set_idle_sleep_prevention_fails(true),
            "awake" => trace.push(window.active_idle_sleep_preventions().into()),
            // Count before the executor runs: a real event loop can stop first.
            "close window" => {
                window.update(|window, _| window.remove_window());
                trace.push(window.active_idle_sleep_preventions().into());
            }
            "delay awake" => {
                window.set_idle_sleep_prevention_delay(std::time::Duration::from_secs(1))
            }
            "wait" => window
                .executor()
                .advance_clock(std::time::Duration::from_secs(2)),
            // The test platform never sleeps, so deliver the event the observers would.
            "system thermal" => view
                .update(&mut window.cx, |view, _, cx| {
                    view.send_system("thermal", cx)
                })
                .map_err(|e| error(e.to_string()))?,
            "image" => trace.push(serde_json::json!(window.read_from_clipboard().and_then(
                |item| match item.entries() {
                    [ClipboardEntry::Image(image)] => Some(image.format.extension()),
                    _ => None,
                }
            ))),
            "copy files" => window.write_to_clipboard(
                ClipboardEntry::ExternalPaths(ExternalPaths(
                    vec!["/mock/一".into(), "/mock/two".into()].into(),
                ))
                .into(),
            ),
            "copy tiff" => window.write_to_clipboard(ClipboardItem::new_image(&Image::from_bytes(
                ImageFormat::Tiff,
                b"II*\0".to_vec(),
            ))),
            "warmed" => trace.push(serde_json::json!(*WARMED.lock().expect("warm fonts"))),
            "copy svg" => window.write_to_clipboard(ClipboardItem::new_image(&Image::from_bytes(
                ImageFormat::Svg,
                b"<svg/>".to_vec(),
            ))),
            "copy huge" => {
                let mut bytes = b"\x89PNG\r\n\x1a\n".to_vec();
                bytes.resize(4_194_305, 0);
                window.write_to_clipboard(ClipboardItem::new_image(&Image::from_bytes(
                    ImageFormat::Png,
                    bytes,
                )));
            }
            other => return Err(error(format!("unknown step {other}"))),
        }
        if let Some(message) = group.take_error() {
            return Err(error(message));
        }
        // Let the group's next poll run the commands the callback queued.
        window
            .executor()
            .advance_clock(std::time::Duration::from_millis(50));
        window.run_until_parked();
        if let Some(message) = group.take_error() {
            return Err(error(message));
        }
    }
    Ok(serde_json::Value::Array(trace).to_string())
}

fn test_release_out(ruby: &Ruby, snapshots: Vec<String>) -> Result<(), Error> {
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    let modifiers = Modifiers::default();
    let left = MouseButton::Left;
    let over_sibling = point(px(156.), px(28.));
    let release = |button, position| {
        PlatformInput::MouseUp(MouseUpEvent {
            position,
            button,
            modifiers,
            click_count: 1,
        })
    };
    let events = [
        PlatformInput::MouseDown(MouseDownEvent {
            position: point(px(24.), px(28.)),
            button: left,
            modifiers,
            click_count: 1,
            first_mouse: false,
        }),
        PlatformInput::MouseMove(MouseMoveEvent {
            position: over_sibling,
            pressed_button: Some(left),
            modifiers,
        }),
        release(MouseButton::Right, over_sibling),
        release(left, over_sibling),
        release(left, point(px(360.), px(28.))),
    ];
    send_mouse(ruby, &mut app, handle, &group, events)
}

// GPUI does not expose Window::handle_a11y_action outside its own crate.
// Drive the actual production listener with typed AccessKit data on the test window.
fn test_accessibility_request(
    ruby: &Ruby,
    snapshots: Vec<String>,
    token: usize,
    kind: String,
) -> Result<String, Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let data = match kind.as_str() {
        "focus" => None,
        "numeric" => Some(accesskit::ActionData::NumericValue(7.25)),
        "custom" => Some(accesskit::ActionData::CustomAction(-7)),
        "text" => Some(accesskit::ActionData::Value("한字".into())),
        "hint" => Some(accesskit::ActionData::ScrollHint(
            accesskit::ScrollHint::BottomEdge,
        )),
        "point" => Some(accesskit::ActionData::ScrollToPoint(accesskit::Point {
            x: 12.5,
            y: -3.0,
        })),
        "offset" => Some(accesskit::ActionData::SetScrollOffset(accesskit::Point {
            x: 3.5,
            y: 7.0,
        })),
        "selection" => Some(accesskit::ActionData::SetTextSelection(
            accesskit::TextSelection {
                anchor: accesskit::TextPosition {
                    node: accesskit::NodeId(4),
                    character_index: 2,
                },
                focus: accesskit::TextPosition {
                    node: accesskit::NodeId(6),
                    character_index: 8,
                },
            },
        )),
        "page" => Some(accesskit::ActionData::ScrollUnit(
            accesskit::ScrollUnit::Page,
        )),
        _ => return Err(error("unsupported request fixture".into())),
    };
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    VisualTestContext::from_window(handle, &app).simulate_accessibility_activation();
    let tree = app
        .update_window(handle, |root, window, cx| {
            window.simulate_next_frame(cx);
            window.draw(cx).clear(cx);
            let tree = window.debug_a11y_tree_json();
            if let Ok(view) = root.downcast::<View>() {
                accessibility::listener(view.downgrade(), token)(data.as_ref(), window, cx);
                tree
            } else {
                None
            }
        })
        .map_err(|e| error(e.to_string()))?;
    if let Some(message) = group.take_error() {
        return Err(error(message));
    }
    tree.ok_or_else(|| error("missing test view or accessibility tree".into()))
}

fn test_accessible_tree(ruby: &Ruby, snapshots: Vec<String>) -> Result<String, Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    VisualTestContext::from_window(handle, &app).simulate_accessibility_activation();
    let tree = app
        .update_window(handle, |_, window, cx| {
            window.simulate_next_frame(cx);
            window.draw(cx).clear(cx);
            window.debug_a11y_tree_json()
        })
        .map_err(|e| error(e.to_string()))?;
    if let Some(message) = group.take_error() {
        return Err(error(message));
    }
    tree.ok_or_else(|| error("no AccessKit tree after test activation".into()))
}

fn test_tip_frames(ruby: &Ruby, snapshots: Vec<String>) -> Result<String, Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    let mut quads = Vec::new();
    // The Ruby fixture requests a 200ms delay. Move out after the visible sample.
    for (position, delay) in [(None, 0), (Some(42.), 100), (None, 150), (Some(650.), 1000)] {
        if let Some(x) = position {
            send_mouse(
                ruby,
                &mut app,
                handle,
                &group,
                [PlatformInput::MouseMove(MouseMoveEvent {
                    position: point(px(x), px(28.)),
                    pressed_button: None,
                    modifiers: Modifiers::default(),
                })],
            )?;
        }
        app.run_until_parked();
        app.executor()
            .advance_clock(std::time::Duration::from_millis(delay));
        app.run_until_parked();
        let count = app
            .update_window(handle, |_, window, cx| {
                window.simulate_next_frame(cx);
                window.draw(cx).clear(cx);
                window.rendered_scene().quads.len()
            })
            .map_err(|e| error(e.to_string()))?;
        if let Some(message) = group.take_error() {
            return Err(error(message));
        }
        quads.push(count);
    }
    Ok(serde_json::json!(quads).to_string())
}

fn test_port_motion(ruby: &Ruby, snapshots: Vec<String>) -> Result<(), Error> {
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    let mut events = Vec::new();
    for x in [42.0, 460.0] {
        let position = point(px(x), px(28.));
        events.push(PlatformInput::MouseMove(MouseMoveEvent {
            position,
            pressed_button: None,
            modifiers: Modifiers::default(),
        }));
        events.push(PlatformInput::MousePressure(MousePressureEvent {
            position,
            pressure: 0.75,
            stage: PressureStage::Force,
            modifiers: Modifiers::default(),
        }));
    }
    send_mouse(ruby, &mut app, handle, &group, events)
}

fn test_auxiliary(ruby: &Ruby, snapshots: Vec<String>) -> Result<(), Error> {
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    let position = point(px(30.), px(20.));
    let button = MouseButton::Middle;
    let events = [
        PlatformInput::MouseDown(MouseDownEvent {
            position,
            button,
            modifiers: Modifiers::default(),
            click_count: 1,
            first_mouse: false,
        }),
        PlatformInput::MouseUp(MouseUpEvent {
            position,
            button,
            modifiers: Modifiers::default(),
            click_count: 1,
        }),
    ];
    send_mouse(ruby, &mut app, handle, &group, events)
}

fn test_pointer(ruby: &Ruby, snapshots: Vec<String>) -> Result<(), Error> {
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    let modifiers = Modifiers {
        shift: true,
        ..Default::default()
    };
    let button = MouseButton::Left;
    let events = [
        PlatformInput::MouseDown(MouseDownEvent {
            position: point(px(82.), px(20.)),
            button,
            modifiers,
            click_count: 1,
            first_mouse: false,
        }),
        PlatformInput::MouseMove(MouseMoveEvent {
            position: point(px(92.), px(20.)),
            pressed_button: Some(button),
            modifiers,
        }),
        PlatformInput::MouseMove(MouseMoveEvent {
            position: point(px(112.), px(20.)),
            pressed_button: Some(button),
            modifiers,
        }),
        PlatformInput::MouseUp(MouseUpEvent {
            position: point(px(112.), px(20.)),
            button,
            modifiers,
            click_count: 1,
        }),
    ];
    send_mouse(ruby, &mut app, handle, &group, events)
}

fn send_mouse(
    ruby: &Ruby,
    app: &mut TestAppContext,
    handle: AnyWindowHandle,
    group: &WindowGroup,
    events: impl IntoIterator<Item = PlatformInput>,
) -> Result<(), Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    for event in events {
        app.run_until_parked();
        app.update_window(handle, |_, window, cx| {
            window.simulate_next_frame(cx);
            window.draw(cx).clear(cx);
            window.dispatch_event(event, cx);
        })
        .map_err(|e| error(e.to_string()))?;
        if let Some(message) = group.take_error() {
            return Err(error(message));
        }
    }
    Ok(())
}

fn test_wheel(
    ruby: &Ruby,
    snapshots: Vec<String>,
    x: i32,
    y: i32,
    deltas: Vec<i32>,
) -> Result<(), Error> {
    test_wheel_keys(ruby, snapshots, x, y, deltas, Vec::new())
}

fn test_wheel_keys(
    ruby: &Ruby,
    snapshots: Vec<String>,
    x: i32,
    y: i32,
    deltas: Vec<i32>,
    keys: Vec<String>,
) -> Result<(), Error> {
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    let position = point(px(x as f32), px(y as f32));
    let hover = PlatformInput::MouseMove(MouseMoveEvent {
        position,
        pressed_button: None,
        modifiers: Modifiers::default(),
    });
    let scroll = deltas.into_iter().map(|delta| {
        PlatformInput::Scroll(ScrollEvent {
            position,
            delta: ScrollDelta::Pixels(point(px(0.), px(delta as f32))),
            ..Default::default()
        })
    });
    send_mouse(
        ruby,
        &mut app,
        handle,
        &group,
        std::iter::once(hover).chain(scroll),
    )?;
    send_keys(ruby, app, handle, group, keys)
}

fn test_keys(ruby: &Ruby, snapshots: Vec<String>, keys: Vec<String>) -> Result<(), Error> {
    drive_keys(ruby, snapshots, keys, None)
}

fn test_scope_dispatch(ruby: &Ruby, snapshots: Vec<String>) -> Result<(), Error> {
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let position = point(px(20.0), px(20.0));
    let events = [
        PlatformInput::MouseDown(MouseDownEvent {
            position,
            button: MouseButton::Left,
            modifiers: Modifiers::default(),
            click_count: 1,
            first_mouse: false,
        }),
        PlatformInput::MouseUp(MouseUpEvent {
            position,
            button: MouseButton::Left,
            modifiers: Modifiers::default(),
            click_count: 1,
        }),
    ];
    send_mouse(ruby, &mut app, handle, &group, events)?;
    app.update(|cx| tick(cx, &group)).map_err(error)?;
    app.run_until_parked();
    if let Some(message) = group.take_error() {
        return Err(error(message));
    }
    Ok(())
}

fn test_scope_selector(ruby: &Ruby, snapshots: Vec<String>) -> Result<(), Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    app.update_window(handle, |_, window, cx| window.draw(cx).clear(cx))
        .map_err(|e| error(e.to_string()))?;
    if let Some(message) = group.take_error() {
        return Err(error(message));
    }
    let mut visual = gpui::VisualTestContext::from_window(handle, &app);
    let recorded = visual.debug_bounds("pad/items[0].🔎").is_some();
    if recorded != cfg!(debug_assertions)
        || recorded != event_scope::debug_selectors()
        || visual.debug_bounds("missing-scope").is_some()
    {
        return Err(error("debug selector visibility mismatch".into()));
    }
    Ok(())
}

fn test_click_keys(
    ruby: &Ruby,
    snapshots: Vec<String>,
    x: i32,
    y: i32,
    keys: Vec<String>,
) -> Result<(), Error> {
    drive_keys(
        ruby,
        snapshots,
        keys,
        Some(point(px(x as f32), px(y as f32))),
    )
}

fn drive_keys(
    ruby: &Ruby,
    snapshots: Vec<String>,
    keys: Vec<String>,
    click: Option<Point<Pixels>>,
) -> Result<(), Error> {
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    if let Some(position) = click {
        let button = MouseButton::Left;
        let events = [
            PlatformInput::MouseDown(MouseDownEvent {
                position,
                button,
                modifiers: Modifiers::default(),
                click_count: 1,
                first_mouse: false,
            }),
            PlatformInput::MouseUp(MouseUpEvent {
                position,
                button,
                modifiers: Modifiers::default(),
                click_count: 1,
            }),
        ];
        send_mouse(ruby, &mut app, handle, &group, events)?;
    }
    send_keys(ruby, app, handle, group, keys)
}

fn send_keys(
    ruby: &Ruby,
    mut app: TestAppContext,
    handle: AnyWindowHandle,
    group: WindowGroup,
    keys: Vec<String>,
) -> Result<(), Error> {
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let os = app.read(|cx| cx.platform_info().os);
    for key in &keys {
        let keystroke = Keystroke::parse_with_os(key, os).map_err(|e| error(e.to_string()))?;
        app.run_until_parked();
        app.update_window(handle, |_, window, cx| {
            window.simulate_next_frame(cx);
            window.draw(cx).clear(cx);
            // Like the OS, hand an unhandled key press to the focused text input.
            window.dispatch_keystroke(keystroke.clone(), cx);
            window.dispatch_event(PlatformInput::KeyUp(KeyUpEvent { keystroke }), cx);
        })
        .map_err(|e| error(e.to_string()))?;
        if let Some(message) = group.take_error() {
            return Err(error(message));
        }
    }
    Ok(())
}

fn test_video_frame(ruby: &Ruby, bytes: String) -> Result<(i32, i32, u8, u8), Error> {
    let mut app = gpui::TestAppContext::single();
    app.skip_drawing();
    let image = app
        .update(|cx| video::frame(&bytes, cx))
        .map_err(|reason| Error::new(ruby.exception_arg_error(), reason))?;
    let size = image.size(0);
    let pixel = image
        .as_bytes(0)
        .and_then(|buffer| buffer.get(0..4))
        .ok_or_else(|| Error::new(ruby.exception_arg_error(), "missing image pixels"))?;
    Ok((size.width.0, size.height.0, pixel[0], pixel[3]))
}

// ImageSource::is_asset_cached is available only with GPUI test-support.
fn test_image_asset(
    ruby: &Ruby,
    snapshots: Vec<String>,
    path: String,
) -> Result<(bool, bool), Error> {
    let (mut app, handle, group) = input_window(ruby, snapshots)?;
    let error = |message: String| Error::new(ruby.exception_runtime_error(), message);
    let source = ImageSource::from(std::path::PathBuf::from(path));
    let checks = app
        .update_window(handle, |_, window, cx| {
            window.draw(cx).clear(cx);
            let before = source.is_asset_cached(cx);
            source.remove_asset(cx);
            (before, source.is_asset_cached(cx))
        })
        .map_err(|e| error(e.to_string()))?;
    if let Some(message) = group.take_error() {
        return Err(error(message));
    }
    Ok(checks)
}

#[magnus::init(name = "gpui_test_platform")]
fn init_test_driver(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("GPUI")?;
    // A checkout identifies an already loaded bridge by its frame validator.
    // Never let the host extension replace the simulator's native_run.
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
    module.define_singleton_method("native_validate", function!(validate, 1))?;
    module.define_singleton_method("native_validate_commands", function!(desktop::validate, 1))?;
    module.define_singleton_method("native_run", function!(simulate, 1))?;
    module.define_singleton_method("test_video_frame", function!(test_video_frame, 1))?;
    module.define_singleton_method("test_draw_windows", function!(test_draw_windows, 2))?;
    module.define_singleton_method("test_draw_labels", function!(test_draw_labels, 1))?;
    module.define_singleton_method("test_mouse_trace", function!(test_mouse_trace, 2))?;
    module.define_singleton_method("test_window_drag", function!(test_window_drag, 3))?;
    module.define_singleton_method("test_image_asset", function!(test_image_asset, 2))?;
    module.define_singleton_method("test_resize_bounds", function!(test_resize_bounds, 1))?;
    module.define_singleton_method("test_window_options", function!(test_window_options, 1))?;
    module.define_singleton_method("test_style", function!(test_style, 1))?;
    module.define_singleton_method("test_canvas_images", function!(test_canvas_images, 2))?;
    module.define_singleton_method("test_button_order", function!(desktop::button_order, 3))?;
    module.define_singleton_method("test_credential_reply", function!(test_credential_reply, 2))?;
    module.define_singleton_method("test_document_window", function!(test_document_window, 2))?;
    module.define_singleton_method("test_release_out", function!(test_release_out, 1))?;
    module.define_singleton_method(
        "test_accessibility_request",
        function!(test_accessibility_request, 3),
    )?;
    module.define_singleton_method("test_accessible_tree", function!(test_accessible_tree, 1))?;
    module.define_singleton_method("test_tip_frames", function!(test_tip_frames, 1))?;
    module.define_singleton_method("test_port_motion", function!(test_port_motion, 1))?;
    module.define_singleton_method("test_auxiliary", function!(test_auxiliary, 1))?;
    module.define_singleton_method("test_pointer", function!(test_pointer, 1))?;
    module.define_singleton_method("test_wheel", function!(test_wheel, 4))?;
    module.define_singleton_method("test_wheel_keys", function!(test_wheel_keys, 5))?;
    module.define_singleton_method("test_keys", function!(test_keys, 2))?;
    module.define_singleton_method("test_scope_dispatch", function!(test_scope_dispatch, 1))?;
    module.define_singleton_method("test_scope_selector", function!(test_scope_selector, 1))?;
    module.define_singleton_method("test_click_keys", function!(test_click_keys, 4))?;
    module.const_set("TEST_PLATFORM", true)
}
