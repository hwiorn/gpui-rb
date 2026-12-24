use std::ops::Range;
use unicode_segmentation::UnicodeSegmentation;

// Native hits and IME ranges can land inside a grapheme (or even a scalar).
pub fn snap(text: &str, offset: usize) -> usize {
    if offset >= text.len() {
        return text.len();
    }
    text.grapheme_indices(true)
        .take_while(|(i, _)| *i <= offset)
        .last()
        .map_or(0, |(i, _)| i)
}

pub fn selection(text: &str, range: Range<usize>) -> Range<usize> {
    let low = range.start.min(range.end);
    let high = range.end.max(range.start);
    let start = snap(text, low);
    if low == high {
        return start..start;
    }
    let end = text
        .grapheme_indices(true)
        .find(|(i, _)| *i >= high)
        .map_or(text.len(), |(i, _)| i);
    start..end
}

pub fn extend(range: Range<usize>, reversed: bool, offset: usize) -> (Range<usize>, bool) {
    let anchor = if reversed { range.end } else { range.start };
    (anchor.min(offset)..anchor.max(offset), offset < anchor)
}

pub fn line(text: &str, cursor: usize) -> Range<usize> {
    let pos = text.floor_char_boundary(cursor);
    let start = text[..pos].rfind('\n').map_or(0, |i| i + 1);
    let mut end = text[pos..].find('\n').map_or(text.len(), |i| pos + i);
    if end < text.len() && text[start..end].ends_with('\r') {
        end -= 1;
    }
    start..end
}

pub fn vertical(text: &str, cursor: usize, down: bool, goal: &mut Option<usize>) -> usize {
    let cursor = snap(text, cursor);
    let current = line(text, cursor);
    let column = *goal.get_or_insert_with(|| text[current.start..cursor].graphemes(true).count());
    let next = if down {
        let Some(delta) = text[current.end..].find('\n') else {
            return text.len();
        };
        line(text, current.end + delta + 1)
    } else {
        if current.start == 0 {
            return 0;
        }
        line(text, current.start - 1)
    };
    text[next.clone()]
        .grapheme_indices(true)
        .nth(column)
        .map_or(next.end, |(i, _)| next.start + i)
}

pub fn utf8_range(text: &str, units: Range<usize>) -> Range<usize> {
    let byte = |offset| {
        let mut count = 0;
        for (index, ch) in text.char_indices() {
            if count >= offset {
                return index;
            }
            count += ch.len_utf16();
        }
        text.len()
    };
    byte(units.start.min(units.end))..byte(units.start.max(units.end))
}

pub fn normalize(text: &str, multiline: bool) -> String {
    let text = text.replace("\r\n", "\n").replace('\r', "\n");
    if multiline {
        text
    } else {
        text.replace('\n', " ")
    }
}

pub fn viewport(previous: usize, cursor: usize, lines: usize, capacity: usize) -> usize {
    previous
        .min(cursor)
        .max((cursor + 1).saturating_sub(capacity))
        .min(lines.saturating_sub(capacity))
}
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn retain_grapheme_column_across_short_and_empty_lines() {
        let text = "a👩‍💻b\n가\n\né한Z";
        let mut col = None;
        let a = vertical(text, "a👩‍💻".len(), true, &mut col);
        assert_eq!(&text[a..], "\n\né한Z");
        let b = vertical(text, a, true, &mut col);
        assert_eq!(&text[b..], "\né한Z");
        let c = vertical(text, b, true, &mut col);
        assert_eq!(&text[c..], "Z");
        assert_eq!(vertical(text, c, false, &mut col), b);
    }

    #[test]
    fn crlf_edges_and_document_boundaries() {
        let text = "abc\r\n한글\n";
        assert_eq!(line(text, 2), 0..3);
        assert_eq!(line(text, 5), 5..11);
        assert_eq!(line(text, 12), 12..12);
        assert_eq!(vertical(text, 6, false, &mut None), 0);
        assert_eq!(vertical(text, 2, false, &mut None), 0);
        assert_eq!(vertical(text, 12, true, &mut None), 12);
        assert_eq!(vertical("", 0, false, &mut None), 0);
    }

    #[test]
    fn clicks_and_selection_never_split_graphemes() {
        let s = "a👩‍💻é";
        assert_eq!(snap(s, 6), 1);
        assert_eq!(snap(s, s.len() - 1), "a👩‍💻".len());
        assert_eq!(selection(s, 4..13), 1..s.len());
        assert_eq!(selection(s, 6..6), 1..1);
        assert_eq!(selection(s, 12..1), 1..12);
        assert_eq!(extend(2..4, false, 1), (1..2, true));
        assert_eq!(extend(1..2, true, 4), (2..4, false));
    }

    #[test]
    fn ime_and_paste() {
        assert_eq!(utf8_range("A😀한", 3..1), 1..5);
        assert_eq!(utf8_range("A😀한", 2..100), 5..8);
        assert_eq!(normalize("a\r\nb\rc", true), "a\nb\nc");
        assert_eq!(normalize("a\r\nb\rc", false), "a b c");
    }

    #[test]
    fn viewport_tracks_cursor_at_both_edges() {
        assert_eq!(viewport(0, 12, 20, 5), 8);
        assert_eq!(viewport(8, 10, 20, 5), 8);
        assert_eq!(viewport(8, 2, 20, 5), 2);
        assert_eq!(viewport(8, 1, 2, 5), 0);
    }
}
