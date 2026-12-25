#[path = "../src/highlights.rs"]
mod highlights;
#[path = "../src/slant.rs"]
mod slant;
#[path = "../src/weight.rs"]
mod weight;
use highlights::*;

#[test]
fn clipped_runs_keep_styles_under_ime() {
    let styles = [
        Highlight {
            end: 5,
            ..Default::default()
        },
        Highlight {
            end: 12,
            weight: weight::Weight::Bold,
            ..Default::default()
        },
    ];
    let segments = segments(&styles, 2..10, Some(&(3..8)));
    assert_eq!(
        segments,
        vec![
            (1, Some(0), false),
            (2, Some(0), true),
            (3, Some(1), true),
            (2, Some(1), false)
        ]
    );
}

#[test]
fn rejects_split_graphemes_and_incomplete_spans() {
    let text = "a👩‍💻";
    let legal = [
        Highlight {
            end: 1,
            ..Default::default()
        },
        Highlight {
            end: 12,
            ..Default::default()
        },
    ];
    assert!(valid(text, &legal));
    assert!(!valid(text, &legal[..1]));
    assert!(!valid(
        text,
        &[
            Highlight {
                end: 5,
                ..Default::default()
            },
            legal[1]
        ]
    ));
    assert!(valid(text, &[]));
}
