use std::ops::Range;
use unicode_segmentation::UnicodeSegmentation;

#[derive(serde::Deserialize, Default, Copy, Clone, PartialEq)]
pub struct Highlight {
    pub end: usize,
    pub color: Option<u32>,
    pub weight: super::weight::Weight,
    pub italic: super::slant::Slant,
}

// A stale highlight list must never produce slices inside a UTF-8 scalar.
pub fn valid(content: &str, spans: &[Highlight]) -> bool {
    if spans.is_empty() {
        return true;
    }
    let mut prev = 0;
    let mut boundaries = content
        .grapheme_indices(true)
        .map(|(i, _)| i)
        .chain([content.len()]);
    for span in spans {
        if span.end <= prev || boundaries.find(|i| *i >= span.end) != Some(span.end) {
            return false;
        }
        prev = span.end;
    }
    prev == content.len()
}

// Intersect each visual row with formatting and IME ranges without dropping
// formatting beneath the composition underline.
pub fn segments(
    spans: &[Highlight],
    row: Range<usize>,
    marked: Option<&Range<usize>>,
) -> Vec<(usize, Option<usize>, bool)> {
    let mut result = Vec::new();
    let mut start = row.start;
    let mut index = spans.partition_point(|span| span.end <= start);
    while start < row.end {
        let span = spans.get(index);
        let mut end = span.map_or(row.end, |s| s.end.min(row.end));
        let mut underline = false;
        if let Some(range) = marked {
            if start < range.start {
                end = end.min(range.start);
            } else if start < range.end {
                end = end.min(range.end);
                underline = true;
            }
        }
        result.push((end - start, span.map(|_| index), underline));
        if span.is_some_and(|s| s.end == end) {
            index += 1;
        }
        start = end;
    }
    result
}
