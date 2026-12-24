use super::*;

pub(super) fn geometry(bounds: Bounds<Pixels>) -> [f32; 4] {
    [
        bounds.origin.x.into(),
        bounds.origin.y.into(),
        bounds.size.width.into(),
        bounds.size.height.into(),
    ]
}

#[derive(Clone)]
pub(super) struct Hook {
    pub route: u64,
    pub id: usize,
    pub generation: u64,
    pub failure: WindowGroup,
}

impl Hook {
    pub(super) fn invoke<T: magnus::TryConvert>(
        &self,
        phase: &'static str,
        json: String,
    ) -> Result<Option<T>, String> {
        if self.failure.failed() {
            return Ok(None);
        }
        bridge()?
            .funcall(
                "dispatch_paint_hook",
                (self.route, self.id, self.generation, phase, json),
            )
            .map_err(|e| e.to_string())
    }

    pub(super) fn fail(&self, message: String, window: &mut Window, cx: &mut App) {
        self.failure.fail(message, cx);
        window.defer(cx, |window, _| window.remove_window());
    }

    pub(super) fn draw(
        &self,
        phase: &'static str,
        payload: String,
        bounds: Bounds<Pixels>,
        window: &mut Window,
        cx: &mut App,
    ) {
        let result = self.invoke::<String>(phase, payload).and_then(|payload| {
            payload
                .map(|json| {
                    canvas_image::painting(|| {
                        serde_json::from_str::<drawing::Drawing>(&json).map_err(|e| e.to_string())
                    })
                })
                .transpose()
        });
        match result {
            Ok(Some(pen)) => pen.paint(bounds, window, cx),
            Ok(None) => (),
            Err(e) => self.fail(e, window, cx),
        }
    }

    pub(super) fn order(&self, count: usize, window: &mut Window, cx: &mut App) -> Vec<usize> {
        match self.invoke::<Vec<usize>>("order", String::new()) {
            Ok(Some(order)) => {
                let mut seen = vec![false; count];
                if order.len() == count
                    && order
                        .iter()
                        .all(|&i| i < count && !std::mem::replace(&mut seen[i], true))
                {
                    return order;
                }
                self.fail("invalid prepaint permutation".into(), window, cx);
            }
            Ok(None) => (),
            Err(e) => self.fail(e, window, cx),
        }
        (0..count).collect()
    }

    pub(super) fn bounds(&self, bounds: Vec<Bounds<Pixels>>, window: &mut Window, cx: &mut App) {
        let boxes: Vec<_> = bounds.into_iter().map(geometry).collect();
        match self.invoke::<bool>("bounds", serde_json::json!(boxes).to_string()) {
            Ok(Some(true)) => self.failure.wake(cx),
            Ok(_) => (),
            Err(e) => self.fail(e, window, cx),
        }
    }
}

#[derive(Deserialize)]
pub(super) struct Surface {
    hook: usize,
    generation: u64,
    style: Appearance,
}

impl Surface {
    pub(super) fn element(&self, route: u64, failure: &WindowGroup) -> AnyElement {
        let hook = Hook {
            route,
            id: self.hook,
            generation: self.generation,
            failure: failure.clone(),
        };
        let surface = canvas(
            move |bounds, window, cx| match hook
                .invoke::<bool>("prepare", serde_json::json!(geometry(bounds)).to_string())
            {
                Ok(Some(true)) => Some(hook),
                Ok(_) => None,
                Err(e) => {
                    hook.fail(e, window, cx);
                    None
                }
            },
            |bounds, ready, window, cx| {
                let Some(hook) = ready else {
                    return;
                };
                hook.draw(
                    "paint",
                    serde_json::json!(geometry(bounds)).to_string(),
                    bounds,
                    window,
                    cx,
                );
            },
        )
        .size_full();
        self.style
            .apply(div().size_full())
            .overflow_hidden()
            .child(surface)
            .into_any_element()
    }
}
