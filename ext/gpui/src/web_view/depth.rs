use serde_json::Value;

/// Ruby's JSON parser refuses more than 100 levels, and a page chooses what it sends.
const MAX_DEPTH: usize = 64;

pub(super) fn readable(value: &Value) -> bool {
    within(value, MAX_DEPTH)
}

fn within(value: &Value, levels: usize) -> bool {
    match value {
        Value::Array(values) => levels > 0 && values.iter().all(|v| within(v, levels - 1)),
        Value::Object(values) => levels > 0 && values.values().all(|v| within(v, levels - 1)),
        _ => true,
    }
}
