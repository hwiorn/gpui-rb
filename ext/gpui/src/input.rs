// Adapted from gpui 0.3.0 examples/input.rs (Apache-2.0; see ../LICENSE-APACHE).
// Copyright 2022 - 2025 Zed Industries, Inc.
// Changes: state synchronization, keyed lifecycle, scoped shortcuts and GPUI Plain styling.
use super::{Node, View, WindowGroup, slant, weight};
use gpui::{prelude::*, *};
use magnus::prelude::*;
use std::ops::Range;
use unicode_segmentation::*;

#[path = "editor.rs"]
mod editor;
#[path = "highlights.rs"]
mod highlights;
pub(super) use highlights::Highlight;
#[path = "navigation.rs"]
mod navigation;

#[derive(serde::Deserialize, Copy, Clone, Default, PartialEq)]
#[serde(default)]
pub(super) struct Options {
    wrap: bool,
    read_only: bool,
    submit: bool,
    visible_lines: Option<usize>,
    line_numbers: bool,
    document: bool,
    selection: Option<[usize; 2]>,
    search_revision: u64,
}

type Snapshot = editor::Snapshot<SharedString>;

const MAX_ROWS: usize = 10;

actions!(
    text_input,
    [
        Undo,
        Redo,
        Submit,
        Newline,
        Backspace,
        Delete,
        Left,
        Right,
        SelectLeft,
        SelectRight,
        SelectAll,
        Up,
        Down,
        SelectUp,
        SelectDown,
        SelectHome,
        SelectEnd,
        Home,
        End,
        ShowCharacterPalette,
        Paste,
        Cut,
        Copy,
    ]
);

#[derive(Clone, Copy)]
enum Direction {
    Up,
    Down,
    Home,
    End,
}

struct TextInput {
    id: usize,
    owner: WeakEntity<View>,
    focus_handle: FocusHandle,
    content: SharedString,
    placeholder: SharedString,
    selected_range: Range<usize>,
    selection_reversed: bool,
    marked_range: Option<Range<usize>>,
    options: Options,
    history: editor::History<Snapshot>,
    highlights: Vec<Highlight>,
    lines: Vec<Range<usize>>,
    upstream: bool,
    multiline: bool,
    goal_column: Option<usize>,
    top_row: usize,
    manual_scroll: bool,
    last_layout: Vec<RowLayout>,
    last_bounds: Option<Bounds<Pixels>>,
    is_selecting: bool,
}

impl TextInput {
    fn snapshot(&self) -> Snapshot {
        Snapshot {
            content: self.content.clone(),
            selection: self.selected_range.clone(),
            reversed: self.selection_reversed,
        }
    }

    fn restore(&mut self, redo: bool, window: &mut Window, cx: &mut Context<Self>) {
        if self.options.read_only || self.marked_range.is_some() {
            return;
        }
        if self.options.document {
            self.dispatch(false, Some(redo), cx);
            return;
        }
        let now = self.snapshot();
        let edit = if redo {
            self.history.redo(now)
        } else {
            self.history.undo(now)
        };
        let Some(edit) = edit else {
            return;
        };
        self.content = edit.content;
        self.selected_range = edit.selection;
        self.selection_reversed = edit.reversed;
        self.invalidate_layout();
        self.publish(false, cx);
        window.notify_text_input_changed(&self.focus_handle);
        cx.notify();
    }

    fn invalidate_layout(&mut self) {
        self.highlights.clear();
        self.manual_scroll = false;
        self.upstream = false;
        self.goal_column = None;
        self.last_layout.clear();
        self.lines.clear();
    }

    fn publish(&self, submit: bool, cx: &mut Context<Self>) {
        self.dispatch(submit, None, cx);
    }

    fn dispatch(&self, submit: bool, history: Option<bool>, cx: &mut Context<Self>) {
        let owner = self.owner.clone();
        let id = self.id;
        let text = self.content.to_string();
        if let Some(parent) = owner.upgrade() {
            parent.update(cx, |view, cx| {
                if view.failure.failed() {
                    return;
                }
                match edit(view.route, id, text, submit, history) {
                    Ok(root) => {
                        view.root = root;
                        view.failure.wake(cx);
                        cx.notify();
                    }
                    Err(message) => {
                        view.failure.fail(message, cx);
                    }
                }
            });
        }
    }

    fn left(&mut self, _: &Left, window: &mut Window, cx: &mut Context<Self>) {
        if self.selected_range.is_empty() {
            self.move_to(self.previous_boundary(self.cursor_offset()), window, cx);
        } else {
            self.move_to(self.selected_range.start, window, cx)
        }
    }

    fn right(&mut self, _: &Right, window: &mut Window, cx: &mut Context<Self>) {
        if self.selected_range.is_empty() {
            self.move_to(self.next_boundary(self.selected_range.end), window, cx);
        } else {
            self.move_to(self.selected_range.end, window, cx)
        }
    }

    fn select_left(&mut self, _: &SelectLeft, window: &mut Window, cx: &mut Context<Self>) {
        self.select_to(self.previous_boundary(self.cursor_offset()), window, cx);
    }

    fn select_right(&mut self, _: &SelectRight, window: &mut Window, cx: &mut Context<Self>) {
        self.select_to(self.next_boundary(self.cursor_offset()), window, cx);
    }

    fn select_all(&mut self, _: &SelectAll, window: &mut Window, cx: &mut Context<Self>) {
        self.move_to(0, window, cx);
        self.select_to(self.content.len(), window, cx)
    }

    fn navigate(
        &mut self,
        direction: Direction,
        extend: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let cursor = self.cursor_offset();
        let mut goal = None;
        let mut upstream = false;
        let offset = if self.options.wrap && !self.lines.is_empty() {
            let row = editor::row_for(&self.lines, cursor, self.upstream);
            match direction {
                Direction::Home => self.lines[row].start,
                Direction::End => {
                    upstream = true;
                    self.lines[row].end
                }
                Direction::Up | Direction::Down => {
                    goal = self.goal_column;
                    let down = matches!(direction, Direction::Down);
                    let next = if down {
                        (row + 1).min(self.lines.len() - 1)
                    } else {
                        row.saturating_sub(1)
                    };
                    let dest =
                        editor::vertical(&self.content, &self.lines, row, cursor, down, &mut goal);
                    upstream = dest == self.lines[next].end;
                    dest
                }
            }
        } else {
            match direction {
                Direction::Home => navigation::line(&self.content, cursor).start,
                Direction::End => navigation::line(&self.content, cursor).end,
                Direction::Up | Direction::Down if !self.multiline => {
                    cx.propagate();
                    return;
                }
                Direction::Up | Direction::Down => {
                    goal = self.goal_column;
                    navigation::vertical(
                        &self.content,
                        cursor,
                        matches!(direction, Direction::Down),
                        &mut goal,
                    )
                }
            }
        };
        if extend {
            self.select_to(offset, window, cx);
        } else {
            self.move_to(offset, window, cx);
        }
        self.upstream = upstream;
        self.goal_column = goal;
    }

    fn newline(&mut self, _: &Newline, window: &mut Window, cx: &mut Context<Self>) {
        if self.multiline && self.marked_range.is_none() {
            self.replace_text_in_range(None, "\n", window, cx);
        } else if self.options.submit {
            self.publish(true, cx);
        } else {
            cx.propagate();
        }
    }

    fn backspace(&mut self, _: &Backspace, window: &mut Window, cx: &mut Context<Self>) {
        self.erase(true, window, cx);
    }

    fn delete(&mut self, _: &Delete, window: &mut Window, cx: &mut Context<Self>) {
        self.erase(false, window, cx);
    }

    fn erase(&mut self, backward: bool, window: &mut Window, cx: &mut Context<Self>) {
        if self.options.read_only || self.marked_range.is_some() {
            return;
        }
        let Some(range) = self.snapshot().deletion(backward) else {
            window.play_system_bell();
            return;
        };
        self.replace_text_in_range(Some(self.range_to_utf16(&range)), "", window, cx);
    }

    fn mouse_select(
        &mut self,
        position: Point<Pixels>,
        extend: bool,
        window: &Window,
        cx: &mut Context<Self>,
    ) {
        let offset = self.index_for_mouse_position(position);
        let upstream = self.last_layout.iter().any(|row| {
            position.y >= row.bounds.top()
                && position.y < row.bounds.bottom()
                && row.start + row.line.text.len() == offset
        });
        if extend {
            self.select_to(offset, window, cx);
        } else {
            self.move_to(offset, window, cx);
        }
        self.upstream = upstream;
    }

    fn on_mouse_down(
        &mut self,
        event: &MouseDownEvent,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if self.marked_range.is_some() {
            self.unmark_text(window, cx);
        }
        self.is_selecting = true;
        window.request_virtual_keyboard();

        self.mouse_select(event.position, event.modifiers.shift, window, cx);
    }

    fn on_mouse_up(&mut self, _: &MouseUpEvent, _window: &mut Window, _: &mut Context<Self>) {
        self.is_selecting = false;
    }

    fn on_mouse_move(
        &mut self,
        event: &MouseMoveEvent,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if self.is_selecting {
            self.mouse_select(event.position, true, window, cx);
        }
    }

    fn show_character_palette(
        &mut self,
        _: &ShowCharacterPalette,
        window: &mut Window,
        _: &mut Context<Self>,
    ) {
        window.show_character_palette();
    }

    fn paste(&mut self, _: &Paste, window: &mut Window, cx: &mut Context<Self>) {
        if self.options.read_only {
            return;
        }
        if let Some(text) = cx.read_from_clipboard().and_then(|item| item.text()) {
            let text = navigation::normalize(&text, self.multiline);
            self.replace_text_in_range(None, &text, window, cx);
        }
    }

    fn copy(&mut self, _: &Copy, _: &mut Window, cx: &mut Context<Self>) {
        if !self.selected_range.is_empty() {
            cx.write_to_clipboard(ClipboardItem::new_string(
                self.content[self.selected_range.clone()].to_string(),
            ));
        }
    }
    fn cut(&mut self, _: &Cut, window: &mut Window, cx: &mut Context<Self>) {
        if self.options.read_only {
            return;
        }
        if !self.selected_range.is_empty() {
            cx.write_to_clipboard(ClipboardItem::new_string(
                self.content[self.selected_range.clone()].to_string(),
            ));
            self.replace_text_in_range(None, "", window, cx)
        }
    }

    fn move_to(&mut self, offset: usize, window: &Window, cx: &mut Context<Self>) {
        self.manual_scroll = false;
        self.upstream = false;
        self.goal_column = None;
        self.selected_range = offset..offset;
        self.selection_reversed = false;
        window.notify_text_selection_changed(&self.focus_handle);
        cx.notify()
    }

    fn cursor_offset(&self) -> usize {
        if self.selection_reversed {
            self.selected_range.start
        } else {
            self.selected_range.end
        }
    }

    fn index_for_mouse_position(&self, position: Point<Pixels>) -> usize {
        if self.content.is_empty() {
            return 0;
        }

        for row in &self.last_layout {
            if position.y < row.bounds.bottom() {
                if position.y < row.bounds.top() {
                    return row.start;
                }
                let hit = row.line.closest_index_for_x(position.x - row.bounds.left());
                return row.start + navigation::snap(&row.line.text, hit);
            }
        }
        self.last_layout
            .last()
            .map_or(self.cursor_offset(), |row| row.start + row.line.text.len())
    }

    fn fragments(&self, range_utf16: Range<usize>) -> Vec<Bounds<Pixels>> {
        let range = self.range_from_utf16(&range_utf16);
        if range.is_empty() && !self.lines.is_empty() {
            let row = editor::row_for(&self.lines, range.start, self.upstream);
            return row
                .checked_sub(self.top_row)
                .and_then(|i| self.last_layout.get(i))
                .and_then(|r| r.fragment(&range))
                .into_iter()
                .collect();
        }
        self.last_layout
            .iter()
            .filter_map(|row| row.fragment(&range))
            .collect()
    }

    fn scroll(&mut self, event: &ScrollEvent, _: &mut Window, cx: &mut Context<Self>) {
        let dy = f32::from(event.delta.pixel_delta(px(30.)).y);
        if dy == 0. || self.lines.len() <= self.line_count() {
            return;
        }
        let delta = (-dy / 30.).round() as isize;
        let next = editor::scroll_top(
            self.top_row,
            if delta == 0 {
                -dy.signum() as isize
            } else {
                delta
            },
            self.lines.len(),
            self.line_count(),
        );
        if next != self.top_row {
            self.top_row = next;
            self.manual_scroll = true;
            cx.stop_propagation();
            cx.notify();
        }
    }

    fn line_count(&self) -> usize {
        if let Some(rows) = self.options.visible_lines {
            return rows.clamp(1, 100);
        }
        if self.options.wrap {
            MAX_ROWS
        } else {
            self.content.split('\n').count().min(MAX_ROWS)
        }
    }

    fn select_to(&mut self, offset: usize, window: &Window, cx: &mut Context<Self>) {
        self.manual_scroll = false;
        self.upstream = false;
        self.goal_column = None;
        (self.selected_range, self.selection_reversed) =
            navigation::extend(self.selected_range.clone(), self.selection_reversed, offset);
        window.notify_text_selection_changed(&self.focus_handle);
        cx.notify()
    }

    fn offset_to_utf16(&self, offset: usize) -> usize {
        let mut utf16_offset = 0;
        let mut utf8_count = 0;

        for ch in self.content.chars() {
            if utf8_count >= offset {
                break;
            }
            utf8_count += ch.len_utf8();
            utf16_offset += ch.len_utf16();
        }

        utf16_offset
    }

    fn range_to_utf16(&self, range: &Range<usize>) -> Range<usize> {
        self.offset_to_utf16(range.start)..self.offset_to_utf16(range.end)
    }

    fn range_from_utf16(&self, range_utf16: &Range<usize>) -> Range<usize> {
        navigation::utf8_range(&self.content, range_utf16.clone())
    }

    fn previous_boundary(&self, offset: usize) -> usize {
        self.content
            .grapheme_indices(true)
            .rev()
            .find_map(|(idx, _)| (idx < offset).then_some(idx))
            .unwrap_or(0)
    }

    fn next_boundary(&self, offset: usize) -> usize {
        self.content
            .grapheme_indices(true)
            .find_map(|(idx, _)| (idx > offset).then_some(idx))
            .unwrap_or(self.content.len())
    }
}

impl EntityInputHandler for TextInput {
    fn text_for_range(
        &mut self,
        range_utf16: Range<usize>,
        actual_range: &mut Option<Range<usize>>,
        _window: &mut Window,
        _cx: &mut Context<Self>,
    ) -> Option<String> {
        let range = self.range_from_utf16(&range_utf16);
        actual_range.replace(self.range_to_utf16(&range));
        Some(self.content[range].to_string())
    }

    fn selected_text_range(
        &mut self,
        _ignore_disabled_input: bool,
        _window: &mut Window,
        _cx: &mut Context<Self>,
    ) -> Option<UTF16Selection> {
        Some(UTF16Selection {
            range: self.range_to_utf16(&self.selected_range),
            reversed: self.selection_reversed,
        })
    }

    fn set_selected_text_range(
        &mut self,
        range_utf16: Range<usize>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.manual_scroll = false;
        self.upstream = false;
        self.goal_column = None;
        let range = self.range_from_utf16(&range_utf16);
        self.selected_range = if self.marked_range.is_some() {
            range
        } else {
            navigation::selection(&self.content, range)
        };
        self.selection_reversed = false;
        window.notify_text_selection_changed(&self.focus_handle);
        cx.notify();
    }

    fn text_length_utf16(
        &mut self,
        _window: &mut Window,
        _cx: &mut Context<Self>,
    ) -> Option<usize> {
        Some(self.content.encode_utf16().count())
    }

    fn marked_text_range(
        &self,
        _window: &mut Window,
        _cx: &mut Context<Self>,
    ) -> Option<Range<usize>> {
        self.marked_range
            .as_ref()
            .map(|range| self.range_to_utf16(range))
    }

    fn unmark_text(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.history.commit(&self.snapshot());
        self.marked_range = None;
        self.selected_range = navigation::selection(&self.content, self.selected_range.clone());
        window.notify_text_input_changed(&self.focus_handle);
        cx.notify();
    }

    fn replace_text_in_range(
        &mut self,
        range_utf16: Option<Range<usize>>,
        new_text: &str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if self.options.read_only {
            return;
        }
        let range = range_utf16
            .as_ref()
            .map(|range_utf16| self.range_from_utf16(range_utf16))
            .or(self.marked_range.clone())
            .unwrap_or(self.selected_range.clone());

        let after = self
            .history
            .replace(self.snapshot(), range.clone(), new_text, false);
        self.invalidate_layout();
        self.content = after.content;
        let cursor = navigation::snap(&self.content, after.selection.start);
        self.selected_range = cursor..cursor;
        self.selection_reversed = false;
        self.marked_range.take();
        self.publish(false, cx);
        window.notify_text_input_changed(&self.focus_handle);
        cx.notify();
    }

    fn replace_and_mark_text_in_range(
        &mut self,
        range_utf16: Option<Range<usize>>,
        new_text: &str,
        new_selected_range_utf16: Option<Range<usize>>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if self.options.read_only {
            return;
        }
        let range = range_utf16
            .as_ref()
            .map(|range_utf16| self.range_from_utf16(range_utf16))
            .or(self.marked_range.clone())
            .unwrap_or(self.selected_range.clone());

        let after = self
            .history
            .replace(self.snapshot(), range.clone(), new_text, true);
        self.invalidate_layout();
        self.content = after.content;
        if !new_text.is_empty() {
            self.marked_range = Some(range.start..range.start + new_text.len());
        } else {
            self.marked_range = None;
        }
        let insertion_start_utf16 = self.offset_to_utf16(range.start);
        let inserted_length_utf16 = new_text.encode_utf16().count();
        self.selected_range = new_selected_range_utf16
            .map(|selected| {
                self.range_from_utf16(
                    &(insertion_start_utf16 + selected.start.min(inserted_length_utf16)
                        ..insertion_start_utf16 + selected.end.min(inserted_length_utf16)),
                )
            })
            .unwrap_or_else(|| range.start + new_text.len()..range.start + new_text.len());
        self.selection_reversed = false;

        self.publish(false, cx);
        window.notify_text_input_changed(&self.focus_handle);
        cx.notify();
    }

    fn bounds_for_range(
        &mut self,
        range_utf16: Range<usize>,
        _bounds: Bounds<Pixels>,
        _window: &mut Window,
        _cx: &mut Context<Self>,
    ) -> Option<Bounds<Pixels>> {
        self.fragments(range_utf16).into_iter().next()
    }

    fn selection_bounds_for_range(
        &mut self,
        range_utf16: Range<usize>,
        _bounds: Bounds<Pixels>,
        _window: &mut Window,
        _cx: &mut Context<Self>,
    ) -> Vec<Bounds<Pixels>> {
        self.fragments(range_utf16)
    }

    fn character_index_for_point(
        &mut self,
        point: gpui::Point<Pixels>,
        _window: &mut Window,
        _cx: &mut Context<Self>,
    ) -> Option<usize> {
        self.last_bounds?.localize(&point)?;
        Some(self.offset_to_utf16(self.index_for_mouse_position(point)))
    }
}

struct RowLayout {
    start: usize,
    line: ShapedLine,
    bounds: Bounds<Pixels>,
}

impl RowLayout {
    fn fragment(&self, range: &Range<usize>) -> Option<Bounds<Pixels>> {
        let end = self.start + self.line.text.len();
        if range.start > end
            || range.end < self.start
            || (!range.is_empty() && range.end == self.start)
        {
            return None;
        }
        let left = self.bounds.left()
            + self
                .line
                .x_for_index(range.start.saturating_sub(self.start));
        let right = if range.end > end {
            self.bounds.right()
        } else {
            self.bounds.left() + self.line.x_for_index(range.end - self.start)
        };
        Some(Bounds::from_corners(
            point(left, self.bounds.top()),
            point(right, self.bounds.bottom()),
        ))
    }
}

struct TextElement {
    input: Entity<TextInput>,
}

struct PrepaintState {
    margin: Pixels,
    gutter: Vec<(ShapedLine, Point<Pixels>)>,
    lines: Vec<Range<usize>>,
    top_row: usize,
    rows: Vec<RowLayout>,
    cursor: Option<PaintQuad>,
    selections: Vec<PaintQuad>,
}

impl Element for TextElement {
    type RequestLayoutState = ();
    type PrepaintState = PrepaintState;

    fn id(&self) -> Option<ElementId> {
        None
    }

    fn source_location(&self) -> Option<&'static core::panic::Location<'static>> {
        None
    }

    fn request_layout(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&gpui::InspectorElementId>,
        window: &mut Window,
        cx: &mut App,
    ) -> (LayoutId, Self::RequestLayoutState) {
        let mut style = Style::default();
        style.size.width = relative(1.).into();
        style.size.height = (window.line_height() * self.input.read(cx).line_count() as f32).into();
        (window.request_layout(style, [], cx), ())
    }

    fn prepaint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&gpui::InspectorElementId>,
        bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        window: &mut Window,
        cx: &mut App,
    ) -> Self::PrepaintState {
        let input = self.input.read(cx);
        let content = input.content.clone();
        let selected_range = input.selected_range.clone();
        let cursor = input.cursor_offset();
        let style = window.text_style();

        let (display_text, text_color) = if content.is_empty() {
            (input.placeholder.clone(), style.color.opacity(0.65))
        } else {
            (content, style.color)
        };

        let mut rows = Vec::new();
        let mut selections = Vec::new();
        let mut caret = None;
        let margin = if input.options.line_numbers {
            px(52.).min(bounds.size.width)
        } else {
            px(0.)
        };
        let text_width = bounds.size.width - margin;
        let width = if input.options.wrap {
            f32::from(text_width).max(1.) - 1.
        } else {
            f32::INFINITY
        };
        let styled_runs = |range: Range<usize>| {
            let base = TextRun {
                len: range.len(),
                font: style.font(),
                color: text_color,
                background_color: None,
                underline: None,
                strikethrough: None,
            };
            if range.is_empty() {
                return vec![base];
            }
            highlights::segments(&input.highlights, range, input.marked_range.as_ref())
                .into_iter()
                .map(|(len, index, marked)| {
                    let mut run = base.clone();
                    run.len = len;
                    if let Some(i) = index {
                        let span = input.highlights[i];
                        if let Some(color) = span.color {
                            run.color = rgb(color).into();
                        }
                        if let Some(weight) = span.weight.label() {
                            run.font.weight = weight;
                        }
                        if let Some(style) = span.italic.chosen() {
                            run.font.style = style;
                        }
                    }
                    if marked {
                        run.underline = Some(UnderlineStyle {
                            color: Some(run.color),
                            thickness: px(1.),
                            wavy: false,
                        });
                    }
                    run
                })
                .collect::<Vec<_>>()
        };
        let lines = editor::visual_lines(&display_text, width, |raw| {
            // visual_lines passes a borrowed slice of the source, excluding CR/LF.
            let start = raw.as_ptr().addr() - display_text.as_ptr().addr();
            let runs = styled_runs(start..start + raw.len());
            let font_size = style.font_size.to_pixels(window.rem_size());
            let shaped =
                window
                    .text_system()
                    .shape_line(raw.to_owned().into(), font_size, &runs, None);
            let mut glyphs = shaped
                .runs
                .iter()
                .flat_map(|run| run.glyphs.iter())
                .peekable();
            raw.char_indices()
                .map(|(offset, _)| {
                    while glyphs.peek().is_some_and(|glyph| glyph.index <= offset) {
                        glyphs.next();
                    }
                    f32::from(glyphs.peek().map_or(shaped.width, |g| g.position.x))
                })
                .collect()
        });
        let logical_row = editor::row_for(&lines, cursor, input.upstream);
        let top_row = if input.manual_scroll {
            editor::scroll_top(input.top_row, 0, lines.len(), input.line_count())
        } else {
            navigation::viewport(input.top_row, logical_row, lines.len(), input.line_count())
        };
        let height = window.line_height();
        let mut gutter = Vec::new();
        if input.options.line_numbers {
            for (i, number) in editor::gutter(&display_text, &lines, top_row, input.line_count())
                .into_iter()
                .enumerate()
            {
                let label = number.map_or_else(|| "↳".to_owned(), |n| n.to_string());
                let run = TextRun {
                    len: label.len(),
                    font: style.font(),
                    color: style.color.opacity(0.72),
                    background_color: None,
                    underline: None,
                    strikethrough: None,
                };
                let label = window
                    .text_system()
                    .shape_line(label.into(), px(12.), &[run], None);
                let pos = point(
                    bounds.left() + margin - px(12.) - label.width,
                    bounds.top() + height * i as f32,
                );
                gutter.push((label, pos));
            }
        }
        for (i, range) in lines
            .iter()
            .skip(top_row)
            .take(input.line_count())
            .enumerate()
        {
            let start = range.start;
            let text = &display_text[range.clone()];
            let display_text: SharedString = text.to_owned().into();
            let runs = styled_runs(range.clone());
            let font_size = style.font_size.to_pixels(window.rem_size());
            let line = window
                .text_system()
                .shape_line(display_text, font_size, &runs, None);

            let shift = if i + top_row == logical_row {
                (line.x_for_index(cursor - start) - text_width + px(3.)).max(px(0.))
            } else {
                px(0.)
            };
            let origin = point(
                bounds.left() + margin - shift,
                bounds.top() + height * i as f32,
            );
            let row = RowLayout {
                start,
                line,
                bounds: Bounds::new(origin, size(text_width + shift, height)),
            };
            if selected_range.is_empty() {
                if i + top_row == logical_row {
                    let x = origin.x + row.line.x_for_index(cursor - start);
                    caret = Some(fill(
                        Bounds::new(point(x, origin.y), size(px(2.), height)),
                        gpui::blue(),
                    ));
                }
            } else if let Some(fragment) = row.fragment(&selected_range) {
                selections.push(fill(fragment, rgba(0x3311ff30)));
            }
            rows.push(row);
        }
        PrepaintState {
            margin,
            gutter,
            lines,
            top_row,
            rows,
            cursor: caret,
            selections,
        }
    }

    fn paint(
        &mut self,
        _id: Option<&GlobalElementId>,
        _inspector_id: Option<&gpui::InspectorElementId>,
        bounds: Bounds<Pixels>,
        _request_layout: &mut Self::RequestLayoutState,
        prepaint: &mut Self::PrepaintState,
        window: &mut Window,
        cx: &mut App,
    ) {
        let focus_handle = self.input.read(cx).focus_handle.clone();
        window.handle_input(
            &focus_handle,
            ElementInputHandler::new(bounds, self.input.clone()),
            cx,
        );
        for (label, pos) in &prepaint.gutter {
            if let Err(error) = label.paint(
                *pos,
                window.line_height(),
                gpui::TextAlign::Left,
                None,
                window,
                cx,
            ) {
                eprintln!("GPUI line number paint failed: {error}");
            }
        }
        let mask = (prepaint.margin > px(0.)).then(|| ContentMask {
            bounds: Bounds::new(
                point(bounds.left() + prepaint.margin, bounds.top()),
                size(bounds.size.width - prepaint.margin, bounds.size.height),
            ),
        });
        window.with_content_mask(mask, |window| {
            for selection in prepaint.selections.drain(..) {
                window.paint_quad(selection);
            }
            for row in &prepaint.rows {
                if let Err(error) = row.line.paint(
                    row.bounds.origin,
                    window.line_height(),
                    gpui::TextAlign::Left,
                    None,
                    window,
                    cx,
                ) {
                    eprintln!("GPUI text paint failed: {error}");
                }
            }

            if focus_handle.is_focused(window)
                && let Some(cursor) = prepaint.cursor.take()
            {
                window.paint_quad(cursor);
            }
        });

        self.input.update(cx, |input, _cx| {
            input.lines = if input.content.is_empty() {
                Vec::new()
            } else {
                std::mem::take(&mut prepaint.lines)
            };
            input.top_row = prepaint.top_row;
            input.last_layout = std::mem::take(&mut prepaint.rows);
            input.last_bounds = Some(bounds);
        });
    }
}

impl Render for TextInput {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        div()
            .flex()
            .key_context("TextInput")
            .track_focus(&self.focus_handle(cx))
            .when(self.marked_range.is_none(), |el| {
                el.on_action(cx.listener(Self::newline))
                    .on_action(
                        cx.listener(|input, _: &Undo, window, cx| input.restore(false, window, cx)),
                    )
                    .on_action(
                        cx.listener(|input, _: &Redo, window, cx| input.restore(true, window, cx)),
                    )
                    .on_action(cx.listener(|input, _: &Submit, _, cx| {
                        if input.options.submit {
                            input.publish(true, cx)
                        } else {
                            cx.propagate()
                        }
                    }))
                    .on_action(cx.listener(Self::backspace))
                    .on_action(cx.listener(Self::delete))
                    .on_action(cx.listener(Self::left))
                    .on_action(cx.listener(Self::right))
                    .on_action(cx.listener(Self::select_left))
                    .on_action(cx.listener(Self::select_right))
                    .on_action(cx.listener(Self::select_all))
                    .on_action(cx.listener(|input, _: &Up, window, cx| {
                        input.navigate(Direction::Up, false, window, cx)
                    }))
                    .on_action(cx.listener(|input, _: &Down, window, cx| {
                        input.navigate(Direction::Down, false, window, cx)
                    }))
                    .on_action(cx.listener(|input, _: &SelectUp, window, cx| {
                        input.navigate(Direction::Up, true, window, cx)
                    }))
                    .on_action(cx.listener(|input, _: &SelectDown, window, cx| {
                        input.navigate(Direction::Down, true, window, cx)
                    }))
                    .on_action(cx.listener(|input, _: &Home, window, cx| {
                        input.navigate(Direction::Home, false, window, cx)
                    }))
                    .on_action(cx.listener(|input, _: &End, window, cx| {
                        input.navigate(Direction::End, false, window, cx)
                    }))
                    .on_action(cx.listener(|input, _: &SelectHome, window, cx| {
                        input.navigate(Direction::Home, true, window, cx)
                    }))
                    .on_action(cx.listener(|input, _: &SelectEnd, window, cx| {
                        input.navigate(Direction::End, true, window, cx)
                    }))
            })
            .on_action(cx.listener(Self::show_character_palette))
            .on_action(cx.listener(Self::paste))
            .on_action(cx.listener(Self::cut))
            .on_action(cx.listener(Self::copy))
            .on_scroll(cx.listener(Self::scroll))
            .on_mouse_down(MouseButton::Left, cx.listener(Self::on_mouse_down))
            .on_mouse_up(MouseButton::Left, cx.listener(Self::on_mouse_up))
            .on_mouse_up_out(MouseButton::Left, cx.listener(Self::on_mouse_up))
            .on_mouse_move(cx.listener(Self::on_mouse_move))
            .border_1()
            .border_color(rgb(0xb8bec6))
            .rounded(px(4.))
            .w_full()
            .overflow_hidden()
            .line_height(px(30.))
            .text_size(px(14.))
            .child(
                div()
                    .h(px(30. * self.line_count() as f32 + 8.))
                    .w_full()
                    .p(px(4.))
                    .child(TextElement { input: cx.entity() }),
            )
    }
}

impl Focusable for TextInput {
    fn focus_handle(&self, _: &App) -> FocusHandle {
        self.focus_handle.clone()
    }
}

fn edit(
    route: u64,
    id: usize,
    text: String,
    submit: bool,
    history: Option<bool>,
) -> Result<Node, String> {
    let ruby = magnus::Ruby::get().map_err(|e| e.to_string())?;
    let module: magnus::RModule = ruby
        .class_object()
        .const_get("GPUI")
        .map_err(|e| e.to_string())?;
    let json: String = match history {
        Some(redo) => module.funcall("dispatch_document_history", (route, id, redo)),
        None => module.funcall("dispatch_edit", (route, id, text, submit)),
    }
    .map_err(|e| e.to_string())?;
    serde_json::from_str(&json).map_err(|e| e.to_string())
}

pub(super) fn element(
    id: usize,
    content: &str,
    placeholder: &str,
    multiline: bool,
    options: Options,
    highlights: &[Highlight],
    (route, group, grab): (u64, &WindowGroup, Option<u64>),
    window: &mut Window,
    cx: &mut Context<View>,
) -> AnyElement {
    let owner = cx.weak_entity();
    let entity = window.use_keyed_state(("input", id), cx, |_, cx| TextInput {
        id,
        owner,
        focus_handle: cx.focus_handle().tab_stop(true),
        content: content.to_owned().into(),
        placeholder: placeholder.to_owned().into(),
        selected_range: if let Some([start, end]) = options.selection {
            navigation::selection(content, start..end)
        } else if options.document {
            0..0
        } else {
            content.len()..content.len()
        },
        selection_reversed: false,
        marked_range: None,
        multiline,
        options,
        history: editor::History::default(),
        highlights: Vec::new(),
        lines: Vec::new(),
        upstream: false,
        goal_column: None,
        top_row: 0,
        manual_scroll: false,
        last_layout: Vec::new(),
        last_bounds: None,
        is_selecting: false,
    });
    entity.update(cx, |editor, cx| {
        let previous = editor.options;
        let new_search = previous.search_revision != options.search_revision;
        let replaced = editor.content.as_ref() != content || previous.document != options.document;
        let reflow = editor.multiline != multiline
            || previous.wrap != options.wrap
            || previous.line_numbers != options.line_numbers
            || previous.visible_lines != options.visible_lines;
        editor.multiline = multiline;
        editor.options = options;
        if replaced {
            editor.history = editor::History::default();
            editor.content = content.to_owned().into();
            editor.marked_range = None;
            editor.selected_range = content.len()..content.len();
            editor.selection_reversed = false;
            window.notify_text_input_changed(&editor.focus_handle);
        }
        if replaced || reflow {
            editor.invalidate_layout();
        }
        if replaced || reflow || previous != options {
            cx.notify();
        }
        // A wrapped find can target identical bytes. A plain redraw must not
        // reapply that match after the user has moved the caret.
        if new_search || replaced || previous.selection != options.selection {
            if let Some([start, end]) = options.selection {
                editor.selected_range = navigation::selection(content, start..end);
                editor.selection_reversed = false;
                editor.manual_scroll = false;
                editor.upstream = false;
                editor.goal_column = None;
                window.notify_text_selection_changed(&editor.focus_handle);
            } else if new_search {
                editor.move_to(editor.cursor_offset(), window, cx);
            }
        }
        if editor.highlights != highlights {
            editor.highlights = if highlights::valid(content, highlights) {
                highlights.to_vec()
            } else {
                eprintln!("GPUI: ignored highlight boundaries that do not match input text");
                Vec::new()
            };
            cx.notify();
        }
        if editor.placeholder.as_ref() != placeholder {
            editor.placeholder = placeholder.to_owned().into();
            cx.notify();
        }
    });
    let handle = entity.read(cx).focus_handle.clone();
    group.grab(route, grab, &handle, window, cx);
    entity.into_any_element()
}

pub(super) fn bind(cx: &mut App) {
    cx.bind_keys([
        KeyBinding::new("cmd-z", Undo, Some("TextInput")),
        KeyBinding::new("cmd-shift-z", Redo, Some("TextInput")),
        KeyBinding::new("ctrl-z", Undo, Some("TextInput")),
        KeyBinding::new("ctrl-y", Redo, Some("TextInput")),
        KeyBinding::new("ctrl-shift-z", Redo, Some("TextInput")),
        KeyBinding::new("cmd-enter", Submit, Some("TextInput")),
        KeyBinding::new("ctrl-enter", Submit, Some("TextInput")),
        KeyBinding::new("enter", Newline, Some("TextInput")),
        KeyBinding::new("backspace", Backspace, Some("TextInput")),
        KeyBinding::new("delete", Delete, Some("TextInput")),
        KeyBinding::new("left", Left, Some("TextInput")),
        KeyBinding::new("right", Right, Some("TextInput")),
        KeyBinding::new("shift-left", SelectLeft, Some("TextInput")),
        KeyBinding::new("shift-right", SelectRight, Some("TextInput")),
        // macOS menus show the first binding of an action, so cmd comes before ctrl.
        KeyBinding::new("cmd-a", SelectAll, Some("TextInput")),
        KeyBinding::new("cmd-v", Paste, Some("TextInput")),
        KeyBinding::new("cmd-c", Copy, Some("TextInput")),
        KeyBinding::new("cmd-x", Cut, Some("TextInput")),
        KeyBinding::new("ctrl-a", SelectAll, Some("TextInput")),
        KeyBinding::new("ctrl-c", Copy, Some("TextInput")),
        KeyBinding::new("ctrl-x", Cut, Some("TextInput")),
        KeyBinding::new("ctrl-v", Paste, Some("TextInput")),
        KeyBinding::new("up", Up, Some("TextInput")),
        KeyBinding::new("down", Down, Some("TextInput")),
        KeyBinding::new("shift-up", SelectUp, Some("TextInput")),
        KeyBinding::new("shift-down", SelectDown, Some("TextInput")),
        KeyBinding::new("shift-home", SelectHome, Some("TextInput")),
        KeyBinding::new("shift-end", SelectEnd, Some("TextInput")),
        KeyBinding::new("home", Home, Some("TextInput")),
        KeyBinding::new("end", End, Some("TextInput")),
        KeyBinding::new("ctrl-cmd-space", ShowCharacterPalette, Some("TextInput")),
    ]);
}
