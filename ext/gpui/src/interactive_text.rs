use super::*;
use unicode_segmentation::UnicodeSegmentation;

#[derive(Deserialize)]
struct Link {
    start: usize,
    end: usize,
    color: Option<u32>,
    id: Option<usize>,
    tooltip: Option<tooltip::Hint>,
    enter: Option<usize>,
    leave: Option<usize>,
}

#[derive(Deserialize)]
struct Paragraph {
    slot: usize,
    content: String,
    size: u16,
    style: Appearance,
    links: Vec<Link>,
}

#[derive(Deserialize)]
#[serde(try_from = "Paragraph")]
pub(super) struct Links(Paragraph);

impl TryFrom<Paragraph> for Links {
    type Error = &'static str;

    fn try_from(data: Paragraph) -> Result<Self, Self::Error> {
        if data.content.len() > 262_144
            || !(1..=1024).contains(&data.size)
            || !(1..=4096).contains(&data.links.len())
        {
            return Err("invalid interactive text dimensions");
        }
        let mut boundaries = data
            .content
            .grapheme_indices(true)
            .map(|(index, _)| index)
            .chain(std::iter::once(data.content.len()))
            .peekable();
        let mut previous = 0;
        for link in &data.links {
            if link.start < previous
                || link.start >= link.end
                || link.color.is_some_and(|c| c > 0xffffff)
                || link.enter.is_some() != link.leave.is_some()
                || link.id.is_none()
                    && link.color.is_none()
                    && link.tooltip.is_none()
                    && link.enter.is_none()
            {
                return Err("invalid interactive text range or color");
            }
            for offset in [link.start, link.end] {
                while boundaries.next_if(|index| *index < offset).is_some() {}
                if boundaries.peek() != Some(&offset) {
                    return Err("interactive text link splits a grapheme");
                }
            }
            previous = link.end;
        }
        Ok(Self(data))
    }
}

impl Links {
    pub(super) fn element(&self, cx: &Context<View>) -> AnyElement {
        let data = &self.0;
        let mut highlights = Vec::with_capacity(data.links.len());
        let mut ranges = Vec::with_capacity(data.links.len());
        let mut ids = Vec::with_capacity(data.links.len());
        for link in &data.links {
            let range = link.start..link.end;
            highlights.push((
                range.clone(),
                HighlightStyle {
                    color: link.color.map(|color| rgb(color).into()),
                    font_weight: link.id.map(|_| FontWeight::BOLD),
                    ..Default::default()
                },
            ));
            if let Some(id) = link.id {
                ranges.push(range);
                ids.push(id);
            }
        }
        let text = StyledText::new(data.content.clone()).with_highlights(highlights);
        let layout = text.layout().clone();
        let element = InteractiveText::new(("interactive-text", data.slot), text);
        let activate = cx.listener(|view, id: &usize, window, cx| view.activate(*id, window, cx));
        let mut element = element;
        let (surfaces, tips): (Vec<_>, Vec<_>) = data
            .links
            .iter()
            .filter_map(|link| Some((link.start..link.end, link.tooltip.clone()?)))
            .partition(|(_, tip)| tip.needs_surface());
        let owner = cx.entity().downgrade();
        if !tips.is_empty() {
            let owner = owner.clone();
            element = element.tooltip(move |index, _, cx| {
                let (_, tip) = tips.iter().find(|(range, _)| range.contains(&index))?;
                Some(tip.build(&owner, cx))
            });
        }
        let mut container = data.style.apply(div()).id(("interactive-line", data.slot));
        if let Some(leave) = data.links.iter().find_map(|link| link.leave) {
            let events: Vec<_> = data
                .links
                .iter()
                .filter_map(|link| Some((link.start..link.end, link.enter?)))
                .collect();
            let hover = cx.listener(|view, id: &usize, window, cx| view.activate(*id, window, cx));
            // The pinned text implementation only reports moves inside its hitbox.
            container = container.on_hover(cx.listener(move |view, inside: &bool, window, cx| {
                if !inside {
                    view.activate(leave, window, cx);
                }
            }));
            element = element.on_hover(move |index, _, window, cx| {
                let token = index
                    .and_then(|ix| events.iter().find(|(r, _)| r.contains(&ix)))
                    .map(|(_, token)| *token)
                    .unwrap_or(leave);
                hover(&token, window, cx);
            });
        }
        container
            .text_size(px(f32::from(data.size)))
            .child(element.on_click(ranges, move |index, window, cx| {
                if let Some(id) = ids.get(index) {
                    activate(id, window, cx);
                }
            }))
            .when(!surfaces.is_empty(), |container| {
                container.child(
                    canvas(
                        move |_, window, cx| {
                            let mut elements = Vec::new();
                            for (range, tip) in surfaces {
                                let Some(start) = layout.position_for_index(range.start) else {
                                    continue;
                                };
                                let Some(end) = layout.position_for_index(range.end) else {
                                    continue;
                                };
                                let height = layout.line_height();
                                if height <= px(0.) {
                                    continue;
                                }
                                let mut origin = start;
                                let mut row = 0;
                                while origin.y <= end.y {
                                    let right = if origin.y == end.y {
                                        end.x
                                    } else {
                                        layout.bounds().right()
                                    };
                                    let width = right - origin.x;
                                    if width > px(0.) {
                                        let surface = div()
                                            .id(SharedString::from(format!(
                                                "text-tip-{}-{row}",
                                                range.start
                                            )))
                                            .w(width)
                                            .h(height);
                                        let mut element =
                                            tip.install(surface, owner.clone()).into_any_element();
                                        element.prepaint_as_root(
                                            origin,
                                            size(
                                                AvailableSpace::Definite(width),
                                                AvailableSpace::Definite(height),
                                            ),
                                            window,
                                            cx,
                                        );
                                        elements.push(element);
                                    }
                                    row += 1;
                                    let next = origin.y + height;
                                    if next <= origin.y {
                                        break;
                                    }
                                    origin = point(layout.bounds().left(), next);
                                }
                            }
                            elements
                        },
                        |_, elements, window, cx| {
                            for mut element in elements {
                                element.paint(window, cx);
                            }
                        },
                    )
                    .absolute()
                    .size_full(),
                )
            })
            .into_any_element()
    }
}
