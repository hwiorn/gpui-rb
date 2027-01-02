//! GPUI names keys by what they type. GTK wants the key symbol and the place on the keyboard.
use super::engine::Typed;
use gpui::{Keystroke, Modifiers};

pub const SHIFT: u32 = 1;
const CONTROL: u32 = 1 << 2;
const ALT: u32 = 1 << 3;
const SUPER: u32 = 1 << 6;
pub const TAB: u32 = 0xff09;
pub const TAB_CODE: u16 = 23;

/// The key with its place and the modifiers held, or nothing when it types several
/// characters at once.
pub fn typed(stroke: &Keystroke) -> Option<(Typed, u16, u32)> {
    let held = state(stroke.modifiers);
    if let Some((value, code)) = named(&stroke.key) {
        return Some((Typed::Named(value), code, held));
    }
    let text = stroke
        .key_char
        .as_deref()
        .unwrap_or(match stroke.key.as_str() {
            "space" => " ",
            key => key,
        });
    let mut letters = text.chars();
    let (Some(letter), None) = (letters.next(), letters.next()) else {
        return None;
    };
    let letter = if stroke.key_char.is_none() && stroke.modifiers.shift {
        letter.to_ascii_uppercase()
    } else {
        letter
    };
    let (code, shifted) = place(&stroke.key);
    // GPUI counts the shift of a symbol such as ! as part of the key.
    let shift = if shifted { SHIFT } else { 0 };
    Some((Typed::Character(letter), code, held | shift))
}

pub fn state(modifiers: Modifiers) -> u32 {
    [
        (modifiers.shift, SHIFT),
        (modifiers.control, CONTROL),
        (modifiers.alt, ALT),
        (modifiers.platform, SUPER),
    ]
    .into_iter()
    .filter_map(|(held, bit)| held.then_some(bit))
    .sum()
}

fn named(key: &str) -> Option<(u32, u16)> {
    Some(match key {
        "backspace" => (0xff08, 22),
        "tab" => (TAB, TAB_CODE),
        "enter" => (0xff0d, 36),
        "escape" => (0xff1b, 9),
        "home" => (0xff50, 110),
        "left" => (0xff51, 113),
        "up" => (0xff52, 111),
        "right" => (0xff53, 114),
        "down" => (0xff54, 116),
        "pageup" => (0xff55, 112),
        "pagedown" => (0xff56, 117),
        "end" => (0xff57, 115),
        "insert" => (0xff63, 118),
        "delete" => (0xffff, 119),
        _ => {
            let number: u32 = key.strip_prefix('f')?.parse().ok()?;
            let code = match number {
                1..=10 => 66 + number,
                11 | 12 => 84 + number,
                _ => return None,
            };
            (0xffbd + number, code as u16)
        }
    })
}

/// The X keycode of a key on a US keyboard, which pages read as its code, and whether the
/// key needs shift there.
fn place(key: &str) -> (u16, bool) {
    const ROWS: [(u16, &str, &str); 4] = [
        (10, "1234567890-=", "!@#$%^&*()_+"),
        (24, "qwertyuiop[]", "QWERTYUIOP{}"),
        (38, "asdfghjkl;'`", "ASDFGHJKL:\"~"),
        (51, "\\zxcvbnm,./", "|ZXCVBNM<>?"),
    ];
    if key == "space" {
        return (65, false);
    }
    ROWS.iter()
        .find_map(|(first, plain, shifted)| {
            let found = |row: &str, shift| row.find(key).map(|index| (first + index as u16, shift));
            found(plain, false).or_else(|| found(shifted, true))
        })
        .unwrap_or_default()
}
