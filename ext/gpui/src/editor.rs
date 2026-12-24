use std::{collections::VecDeque, ops::Range};
use unicode_segmentation::UnicodeSegmentation;

pub struct History<T> {
    undo: VecDeque<T>,
    redo: Vec<T>,
    pending: Option<T>,
}

impl<T> Default for History<T> {
    fn default() -> Self {
        Self {
            undo: VecDeque::new(),
            redo: Vec::new(),
            pending: None,
        }
    }
}

impl<T> History<T> {
    pub fn record(&mut self, before: T) {
        self.redo.clear();
        if self.undo.len() == 100 {
            self.undo.pop_front();
        }
        self.undo.push_back(before);
    }

    pub fn undo(&mut self, current: T) -> Option<T> {
        let before = self.undo.pop_back()?;
        self.redo.push(current);
        Some(before)
    }

    pub fn redo(&mut self, current: T) -> Option<T> {
        let after = self.redo.pop()?;
        self.undo.push_back(current);
        Some(after)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Snapshot<S> {
    pub content: S,
    pub selection: Range<usize>,
    pub reversed: bool,
}

impl<S: AsRef<str>> Snapshot<S> {
    // Compute the edit range without selecting it: undo needs the user's caret.
    pub fn deletion(&self, backward: bool) -> Option<Range<usize>> {
        if !self.selection.is_empty() {
            return Some(self.selection.clone());
        }
        let pos = self.selection.start;
        let text = self.content.as_ref();
        if backward {
            let prev = text[..pos].grapheme_indices(true).next_back()?.0;
            Some(prev..pos)
        } else {
            let next = text[pos..].graphemes(true).next()?;
            Some(pos..pos + next.len())
        }
    }
}

impl<S: AsRef<str> + From<String>> History<Snapshot<S>> {
    pub fn replace(
        &mut self,
        before: Snapshot<S>,
        range: Range<usize>,
        text: &str,
        composing: bool,
    ) -> Snapshot<S> {
        let mut content = before.content.as_ref().to_owned();
        content.replace_range(range.clone(), text);
        let pos = range.start + text.len();
        let after = Snapshot {
            content: content.into(),
            selection: pos..pos,
            reversed: false,
        };
        // Reconversion may first mark unchanged text. Keep the original even then.
        self.pending.get_or_insert(before);
        if !composing || text.is_empty() {
            self.commit(&after);
        }
        after
    }

    pub fn commit(&mut self, after: &Snapshot<S>) {
        if let Some(before) = self.pending.take()
            && before.content.as_ref() != after.content.as_ref()
        {
            self.record(before);
        }
    }
}

// The measure callback returns cumulative advances, one per Unicode scalar.
// Byte ranges reference the source buffer; wrapping never inserts a newline.
pub fn visual_lines(
    text: &str,
    width: f32,
    mut measure: impl FnMut(&str) -> Vec<f32>,
) -> Vec<Range<usize>> {
    let mut rows = Vec::new();
    let mut base = 0;
    for raw in text.split('\n') {
        let line = if base + raw.len() < text.len() {
            raw.strip_suffix('\r').unwrap_or(raw)
        } else {
            raw
        };
        let mut start = 0;
        if width.is_finite() && !line.is_empty() {
            let x = measure(line);
            let mut prev = 0.;
            let mut origin = 0.;
            let mut chars = 0;
            for (i, cluster) in line.grapheme_indices(true) {
                chars += cluster.chars().count();
                let end = x[chars - 1];
                if i > start && end - origin > width {
                    rows.push(base + start..base + i);
                    start = i;
                    origin = prev;
                }
                prev = end;
            }
        }
        rows.push(base + start..base + line.len());
        base += raw.len() + 1;
    }
    rows
}

pub fn row_for(lines: &[Range<usize>], offset: usize, upstream: bool) -> usize {
    let row = lines
        .partition_point(|line| line.start <= offset)
        .saturating_sub(1);
    if upstream && row > 0 && lines[row - 1].end == offset {
        row - 1
    } else {
        row
    }
}

pub fn vertical(
    text: &str,
    rows: &[Range<usize>],
    row: usize,
    cursor: usize,
    down: bool,
    goal: &mut Option<usize>,
) -> usize {
    let column = *goal.get_or_insert_with(|| text[rows[row].start..cursor].graphemes(true).count());
    if !down && row == 0 {
        return 0;
    }
    let Some(next) = rows.get(if down { row + 1 } else { row - 1 }) else {
        return text.len();
    };
    text[next.clone()]
        .grapheme_indices(true)
        .nth(column)
        .map_or(next.end, |(i, _)| next.start + i)
}

pub fn gutter(text: &str, rows: &[Range<usize>], first: usize, count: usize) -> Vec<Option<usize>> {
    let mut before = text.match_indices('\n').map(|(i, _)| i + 1).peekable();
    let mut line = 1;
    rows.iter()
        .skip(first)
        .take(count)
        .map(|row| {
            while before.next_if(|i| *i <= row.start).is_some() {
                line += 1;
            }
            (row.start == 0 || text.as_bytes()[row.start - 1] == b'\n').then_some(line)
        })
        .collect()
}

pub fn scroll_top(top: usize, delta: isize, total: usize, visible: usize) -> usize {
    top.saturating_add_signed(delta)
        .min(total.saturating_sub(visible))
}
