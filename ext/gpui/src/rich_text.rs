use super::*;

#[derive(Deserialize)]
pub(super) struct Runs {
    #[serde(default)]
    mode: Mode,
    spans: Vec<Span>,
}

#[derive(Deserialize)]
pub(super) struct Paragraph {
    #[serde(flatten)]
    runs: Runs,
    style: Appearance,
    size: f32,
}

#[derive(Deserialize)]
struct Span {
    content: String,
    weight: weight::Weight,
    color: Option<u32>,
    italic: bool,
    background: Option<u32>,
    font: Option<String>,
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "lowercase")]
enum Mode {
    #[default]
    Highlights,
    Default,
    Runs,
}

impl Runs {
    /// `style` is the paragraph's own style, which the window does not know yet.
    pub(super) fn styled(&self, style: &Appearance, window: &Window) -> StyledText {
        let inherited = || {
            let mut text = window.text_style();
            text.refine(style.apply_without_hover(div()).text_style());
            text
        };
        let mut content = String::new();
        let mut highlights = Vec::with_capacity(self.spans.len());
        let mut fonts = Vec::new();
        for span in &self.spans {
            // GPUI expects UTF-8 byte offsets, not character indices.
            let start = content.len();
            content.push_str(&span.content);
            if let Some(font) = &span.font {
                fonts.push((start..content.len(), SharedString::from(font.clone())));
            }
            let highlight = HighlightStyle {
                background_color: span.background.map(|color| rgb(color).into()),
                color: span.color.map(|color| rgb(color).into()),
                font_weight: span.weight.label(),
                font_style: span.italic.then_some(FontStyle::Italic),
                ..Default::default()
            };
            highlights.push((start..content.len(), highlight));
        }
        let text = StyledText::new(content);
        let text = match self.mode {
            Mode::Highlights => text.with_highlights(highlights),
            Mode::Default => text.with_default_highlights(&inherited(), highlights),
            Mode::Runs => {
                let base = inherited();
                let runs = highlights
                    .into_iter()
                    .map(|(range, highlight)| {
                        let mut run = base.to_run(range.len());
                        if let Some(color) = highlight.color {
                            run.color = color;
                        }
                        if highlight.background_color.is_some() {
                            run.background_color = highlight.background_color;
                        }
                        if let Some(weight) = highlight.font_weight {
                            run.font.weight = weight;
                        }
                        if let Some(style) = highlight.font_style {
                            run.font.style = style;
                        }
                        run
                    })
                    .collect();
                text.with_runs(runs)
            }
        };
        if fonts.is_empty() {
            text
        } else {
            text.with_font_family_overrides(fonts)
        }
    }
}

impl Paragraph {
    pub(super) fn element(&self, window: &Window) -> AnyElement {
        self.style
            .apply(div())
            .text_size(px(self.size))
            .child(self.runs.styled(&self.style, window))
            .into_any_element()
    }
}
