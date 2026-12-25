// Free of GPUI types so tests/highlights.rs can compile this file alone.
use serde::Deserialize;

#[derive(Clone, Copy, Debug, Deserialize, PartialEq)]
#[serde(rename_all = "snake_case")]
pub enum Named {
    Oblique,
}

/// Upright or italic as a flag, or a named slant.
#[derive(Clone, Copy, Debug, Deserialize, PartialEq)]
#[serde(untagged)]
pub enum Slant {
    Italic(bool),
    Named(Named),
}

impl Default for Slant {
    fn default() -> Self {
        Self::Italic(false)
    }
}
