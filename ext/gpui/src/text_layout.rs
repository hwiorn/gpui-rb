use super::*;
use std::cell::RefCell;

thread_local! {
    static CURRENT: RefCell<Option<gpui::TextLayout>> = const { RefCell::new(None) };
}

// Keep the native Rc on the UI thread only while dispatching its own report.
// Even unwinding or a nested dispatch must restore the previous layout.
struct LayoutScope(Option<gpui::TextLayout>);

impl Drop for LayoutScope {
    fn drop(&mut self) {
        CURRENT.replace(self.0.take());
    }
}

fn line_data(line: &WrappedLineLayout) -> serde_json::Value {
    let boundaries: Vec<_> = line
        .wrap_boundaries()
        .iter()
        .map(|b| (b.run_ix, b.glyph_ix))
        .collect();
    let runs: Vec<_> = line
        .runs()
        .iter()
        .map(|run| {
            let glyphs: Vec<_> = run
                .glyphs
                .iter()
                .map(|g| {
                    (
                        g.index,
                        f32::from(g.position.x),
                        f32::from(g.position.y),
                        g.id.0,
                        g.is_emoji,
                    )
                })
                .collect();
            (run.font_id.0, glyphs)
        })
        .collect();
    serde_json::json!({
        "length": line.len(), "width": f32::from(line.width()), "font_size": f32::from(line.font_size()),
        "ascent": f32::from(line.ascent()), "descent": f32::from(line.descent()),
        "wrap_boundaries": boundaries, "runs": runs,
    })
}

pub(super) fn query(ruby: &Ruby, op: String, x: f64, y: f64) -> Result<String, Error> {
    let layout = CURRENT
        .with(|slot| slot.borrow().clone())
        .ok_or_else(|| Error::new(ruby.exception_runtime_error(), "expired text layout"))?;
    if !(x.abs() <= 16_777_216.0 && y.abs() <= 16_777_216.0) {
        return Err(Error::new(
            ruby.exception_arg_error(),
            "invalid layout coordinate",
        ));
    }
    let index = x as usize;
    if matches!(op.as_str(), "line" | "position")
        && (x != index as f64 || !layout.text().is_char_boundary(index))
    {
        return Err(Error::new(ruby.exception_arg_error(), "invalid text index"));
    }
    let value = match op.as_str() {
        "line" => serde_json::json!(
            layout
                .line_layout_for_index(index)
                .map(|line| line_data(&line))
        ),
        "lines" => serde_json::Value::Array(
            layout
                .line_layouts()
                .iter()
                .map(|line| line_data(line))
                .collect(),
        ),
        "position" => serde_json::json!(
            layout
                .position_for_index(index)
                .map(|p| [f32::from(p.x), f32::from(p.y)])
        ),
        "hit" => {
            let hit = layout.index_for_position(point(px(x as f32), px(y as f32)));
            serde_json::json!([hit.unwrap_or_else(|i| i), hit.is_ok()])
        }
        _ => {
            return Err(Error::new(
                ruby.exception_arg_error(),
                "unknown layout query",
            ));
        }
    };
    Ok(value.to_string())
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Paint {
    Both,
    Background,
    Foreground,
    None,
}

#[derive(Deserialize)]
pub(super) struct Probe {
    #[serde(flatten)]
    source: Source,
    id: String,
    request: u64,
    size: f32,
    style: Appearance,
    paint: Paint,
    indices: Vec<usize>,
    points: Vec<[f32; 2]>,
    highlights: Vec<(usize, usize, u32)>,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Source {
    Content(String),
    Rich(rich_text::Runs),
}

type Notify = Box<dyn FnOnce(Result<String, String>, &mut Window, &mut App)>;

struct Measured {
    text: StyledText,
    paint: Paint,
    indices: Vec<usize>,
    points: Vec<[f32; 2]>,
    notify: Option<Notify>,
}

impl Probe {
    pub(super) fn element(&self, window: &Window, cx: &Context<View>) -> AnyElement {
        let id = self.id.clone();
        let request = self.request;
        let listener = cx.listener(move |view, report: &Result<String, String>, window, cx| {
            if view.failure.failed() {
                return;
            }
            let result = match report {
                Ok(wire) => bridge().and_then(|module| {
                    module
                        .funcall::<_, _, Option<String>>(
                            "dispatch_text_layout",
                            (view.route, id.as_str(), request, wire.as_str()),
                        )
                        .map_err(|e| e.to_string())
                }),
                Err(message) => Err(message.clone()),
            };
            if !matches!(&result, Ok(None)) {
                interactive::finish(result, view, window, cx);
            }
        });
        let marks = self.highlights.iter().map(|&(start, end, color)| {
            (
                start..end,
                HighlightStyle {
                    background_color: Some(rgb(color).into()),
                    ..Default::default()
                },
            )
        });
        let measured = Measured {
            text: match &self.source {
                Source::Content(content) => StyledText::new(content.clone()).with_highlights(marks),
                Source::Rich(runs) => runs.styled(&self.style, window),
            },
            paint: self.paint,
            indices: self.indices.clone(),
            points: self.points.clone(),
            notify: Some(Box::new(move |result, window, cx| {
                listener(&result, window, cx)
            })),
        };
        self.style
            .apply(div())
            .text_size(px(self.size))
            .child(measured)
            .into_any_element()
    }
}

impl Measured {
    fn report(&self) -> String {
        let layout = self.text.layout();
        let lines = layout.line_layouts();
        let metrics: Vec<_> = lines
            .iter()
            .map(|line| {
                (
                    line.len(),
                    f32::from(line.width()),
                    f32::from(line.ascent()),
                    f32::from(line.descent()),
                    line.wrap_boundaries().len(),
                )
            })
            .collect();
        let positions: Vec<_> = self
            .indices
            .iter()
            .map(|&i| {
                layout
                    .position_for_index(i)
                    .map(|pt| [f32::from(pt.x), f32::from(pt.y)])
            })
            .collect();
        // Identical logical lines may share the same cached layout Arc.
        let mut offset = 0;
        let ends: Vec<_> = lines
            .iter()
            .map(|line| {
                offset += line.len() + 1;
                offset - 1
            })
            .collect();
        let line_indices: Vec<_> = self
            .indices
            .iter()
            .map(|i| {
                let row = ends.partition_point(|end| end < i);
                (row < ends.len()).then_some(row)
            })
            .collect();
        let hits: Vec<_> = self
            .points
            .iter()
            .map(
                |&[x, y]| match layout.index_for_position(point(px(x), px(y))) {
                    Ok(i) => (i, true),
                    Err(i) => (i, false),
                },
            )
            .collect();
        let bounds = layout.bounds();
        serde_json::json!({
            "bounds": [f32::from(bounds.left()), f32::from(bounds.top()), f32::from(bounds.size.width), f32::from(bounds.size.height)],
            "length": layout.len(), "line_height": f32::from(layout.line_height()),
            "text": layout.text(), "wrapped_text": layout.wrapped_text(),
            "positions": positions, "line_indices": line_indices, "hits": hits, "lines": metrics,
        }).to_string()
    }
}

impl Element for Measured {
    type RequestLayoutState = ();
    type PrepaintState = ();

    fn id(&self) -> Option<ElementId> {
        None
    }
    fn source_location(&self) -> Option<&'static core::panic::Location<'static>> {
        None
    }

    fn request_layout(
        &mut self,
        id: Option<&GlobalElementId>,
        inspector: Option<&InspectorElementId>,
        window: &mut Window,
        cx: &mut App,
    ) -> (LayoutId, ()) {
        Element::request_layout(&mut self.text, id, inspector, window, cx)
    }

    fn prepaint(
        &mut self,
        id: Option<&GlobalElementId>,
        inspector: Option<&InspectorElementId>,
        bounds: Bounds<Pixels>,
        state: &mut (),
        window: &mut Window,
        cx: &mut App,
    ) {
        Element::prepaint(&mut self.text, id, inspector, bounds, state, window, cx)
    }

    fn paint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector: Option<&InspectorElementId>,
        _bounds: Bounds<Pixels>,
        _state: &mut (),
        _prepaint: &mut (),
        window: &mut Window,
        cx: &mut App,
    ) {
        let mut paint = || {
            let layout = self.text.layout();
            if matches!(self.paint, Paint::Both | Paint::Background) {
                layout
                    .paint_background(window, cx)
                    .map_err(|e| e.to_string())?;
            }
            if matches!(self.paint, Paint::Both | Paint::Foreground) {
                layout
                    .paint_foreground(window, cx)
                    .map_err(|e| e.to_string())?;
            }
            Ok(self.report())
        };
        let result = paint();
        if let Some(notify) = self.notify.take() {
            let layout = self.text.layout().clone();
            window.defer(cx, move |window, cx| {
                let _scope = LayoutScope(CURRENT.replace(Some(layout)));
                notify(result, window, cx);
            });
        }
    }
}
