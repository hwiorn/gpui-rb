use super::{Node, View, WindowGroup, bridge, canvas_image};
use gpui::{prelude::*, *};
use magnus::prelude::*;
use serde::Deserialize;
use std::num::NonZeroU16;

#[derive(Clone, Copy, Deserialize)]
pub(super) struct Query {
    id: usize,
    generation: u64,
    #[serde(default)]
    fractional: bool,
    width: Option<NonZeroU16>,
    height: Option<NonZeroU16>,
}

impl Query {
    fn content(self, route: u64, size: Size<Pixels>) -> Result<Option<Node>, String> {
        // Layout uses fractional logical pixels; Ruby breakpoints use whole
        // pixels. The saturating conversion allows collapsed (zero) boxes.
        let width = f32::from(size.width);
        let height = f32::from(size.height);
        let module = bridge()?;
        let payload: Option<String> = if self.fractional {
            module.funcall(
                "dispatch_container_query",
                (
                    route,
                    self.id,
                    self.generation,
                    f64::from(width),
                    f64::from(height),
                ),
            )
        } else {
            module.funcall(
                "dispatch_container_query",
                (route, self.id, self.generation, width as u16, height as u16),
            )
        }
        .map_err(|error| error.to_string())?;
        payload
            .map(|json| {
                canvas_image::painting(|| serde_json::from_str(&json))
                    .map_err(|error| error.to_string())
            })
            .transpose()
    }

    pub(super) fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        cx: &mut Context<View>,
    ) -> AnyElement {
        let query = *self;
        let failure = failure.clone();
        let render = cx.processor(move |_, size, window, cx| {
            if !failure.failed() {
                match query.content(route, size) {
                    Ok(Some(node)) => return node.element(route, &failure, window, cx),
                    Ok(None) => {} // The frame was replaced before prepaint.
                    Err(error) => {
                        failure.fail(error, cx);
                        window.defer(cx, |window, _| window.remove_window());
                    }
                }
            }
            div().into_any_element()
        });

        gpui::container_query(render)
            .when_some(self.width, |element, n| element.w(px(f32::from(n.get()))))
            .when_some(self.height, |element, n| element.h(px(f32::from(n.get()))))
            .into_any_element()
    }
}
