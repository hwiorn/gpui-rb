#[path = "../src/web_view/depth.rs"]
mod depth;

#[test]
fn refuses_values_ruby_cannot_parse() {
    let nested = |levels: usize| {
        serde_json::from_str(&("[".repeat(levels) + &"]".repeat(levels))).expect("JSON")
    };
    assert!(depth::readable(&nested(64)));
    assert!(!depth::readable(&nested(65)));
    assert!(!depth::readable(&serde_json::json!({ "a": nested(64) })));
    assert!(depth::readable(&serde_json::json!(["a", 1, null])));
}
