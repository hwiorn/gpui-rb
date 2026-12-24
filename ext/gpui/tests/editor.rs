#[path = "../src/editor.rs"]
mod editor;
use editor::*;

#[test]
fn history_is_bounded_and_branching() {
    let mut h = History::default();
    for i in 0..150 {
        h.record(i);
    }
    let first = h.undo(150).unwrap();
    assert_eq!(first, 149);
    assert_eq!(h.redo(first), Some(150));
    assert_eq!(h.undo(150), Some(149));
    h.record(149);
    assert_eq!(h.redo(151), None);
    let mut n = 0;
    while h.undo(0).is_some() {
        n += 1;
    }
    assert_eq!(n, 100);
}

#[test]
fn widths_preserve_hard_breaks_and_clusters() {
    let source = "A👩‍💻é\r\n한\n\n";
    let lines = visual_lines(source, 3., |s| {
        let mut x = 0.;
        s.chars()
            .map(|c| {
                x += if c == 'A' { 1. } else { 2. };
                x
            })
            .collect()
    });
    let text: Vec<_> = lines.iter().map(|r| &source[r.clone()]).collect();
    assert_eq!(text, ["A", "👩‍💻", "é", "한", "", ""]);
    assert_eq!(row_for(&lines, 1, false), 1);
    assert_eq!(row_for(&lines, 1, true), 0);
}

#[test]
fn proportional_width_and_vertical_selection() {
    let s = "MiWi";
    let rows = visual_lines(s, 4., |_| vec![3., 4., 7., 8.]);
    assert_eq!(rows, [0..2, 2..4]);
    assert_eq!(vertical(s, &rows, 0, 1, true, &mut None), 3);
}

fn caret(text: &str, offset: usize) -> Snapshot<String> {
    Snapshot {
        content: text.to_owned(),
        selection: offset..offset,
        reversed: false,
    }
}

#[test]
fn unchanged_reconversion_then_changed_commit_is_one_edit() {
    let mut history = History::default();
    let original = caret("A", 1);
    let marked = history.replace(original.clone(), 0..1, "A", true);
    let changed = history.replace(marked, 0..1, "B", false);
    assert_eq!(changed.content, "B");
    assert_eq!(history.undo(changed), Some(original.clone()));
    assert_eq!(history.redo(original), Some(caret("B", 1)));
}

#[test]
fn cancelled_composition_keeps_redo_and_unmark_commits_once() {
    let mut history = History::default();
    let initial = caret("A", 1);
    let change = history.replace(initial.clone(), 1..1, "B", false);
    let before = history.undo(change.clone()).unwrap();
    let marked = history.replace(before, 1..1, "ᄀ", true);
    let cancelled = history.replace(marked, 1..4, "", false);
    assert_eq!(history.redo(cancelled), Some(change.clone()));
    let marked = history.replace(change.clone(), 2..2, "ᄀ", true);
    let korean = history.replace(marked, 2..5, "각", true);
    history.commit(&korean);
    assert_eq!(history.undo(korean), Some(change));
    assert_eq!(history.undo(initial.clone()), Some(initial));
}

#[test]
fn deletion_then_undo_then_typing_uses_original_caret() {
    for (offset, backward, expected) in [(2, true, "abc"), (1, false, "acb")] {
        let original = caret("ab", offset);
        let mut history = History::default();
        let range = original.deletion(backward).unwrap();
        let after = history.replace(original.clone(), range, "", false);
        assert_eq!(after, caret("a", 1));
        let undo = history.undo(after).unwrap();
        assert_eq!(undo, original);
        let typed = history.replace(undo.clone(), undo.selection, "c", false);
        assert_eq!(typed.content, expected);
        assert!(history.redo(typed).is_none());
    }
}

#[test]
fn erase_handles_real_selections_and_graphemes() {
    let mut history = History::default();
    let mut original = caret("a👩‍💻z", 1);
    assert_eq!(original.deletion(false), Some(1..12));
    original.selection = 1..13;
    original.reversed = true;
    let deleted = history.replace(
        original.clone(),
        original.deletion(true).unwrap(),
        "",
        false,
    );
    assert_eq!(deleted, caret("a", 1));
    assert_eq!(history.undo(deleted), Some(original));
    assert_eq!(caret("a", 0).deletion(true), None);
    assert_eq!(caret("a", 1).deletion(false), None);
}

#[test]
fn gutter_follows_viewport_without_numbering_continuations() {
    let text = "abcd\r\n한\n\ne";
    let lines = visual_lines(text, 2., |s| {
        (1..=s.chars().count()).map(|x| x as f32).collect()
    });
    assert_eq!(
        gutter(text, &lines, 0, 4),
        vec![Some(1), None, Some(2), Some(3)]
    );
    assert_eq!(gutter(text, &lines, 1, 2), vec![None, Some(2)]);
    assert_eq!(gutter(text, &lines, 4, 9), vec![Some(4)]);
    assert_eq!(scroll_top(100, 3, 200, 12), 103);
    assert_eq!(scroll_top(1, -8, 200, 12), 0);
    assert_eq!(scroll_top(185, 9, 200, 12), 188);
}
