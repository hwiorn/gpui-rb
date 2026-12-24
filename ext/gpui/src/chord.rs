use super::View;
use gpui::{Context, FocusHandle, Keystroke, Window};
use std::collections::HashMap;
use std::time::Duration;

/// How long a scope waits for the next stroke of a chord.
const PATIENCE: Duration = Duration::from_secs(1);

const CTRL_ALT_CMD: u8 = 2 | 4 | 8;

#[derive(Clone, Debug, PartialEq)]
struct Stroke {
    flags: u8,
    key: String,
}

impl Stroke {
    /// Ruby has checked and ordered the modifiers.
    fn parse(text: &str) -> Self {
        let mut stroke = Self {
            flags: 0,
            key: text.to_owned(),
        };
        // The bits match interactive::flags.
        let modifiers = [("shift-", 1), ("alt-", 2), ("ctrl-", 4), ("cmd-", 8)];
        while let Some((rest, bit)) = modifiers.iter().find_map(|(name, bit)| {
            let rest = stroke.key.strip_prefix(name)?;
            (!rest.is_empty()).then(|| (rest.to_owned(), bit))
        }) {
            stroke.flags |= bit;
            stroke.key = rest;
        }
        stroke
    }

    fn pressed(stroke: &Keystroke) -> Self {
        Self {
            flags: super::interactive::flags(stroke.modifiers),
            key: stroke.key.to_ascii_lowercase(),
        }
    }

    /// Whether a text field would insert this key.
    fn types(&self) -> bool {
        self.flags & CTRL_ALT_CMD == 0 && (self.key == "space" || self.key.chars().count() == 1)
    }

    fn name(&self) -> String {
        let modifiers = [(4, "ctrl-"), (2, "alt-"), (1, "shift-"), (8, "cmd-")];
        let mut name: String = modifiers
            .iter()
            .filter(|(bit, _)| self.flags & bit != 0)
            .map(|(_, name)| *name)
            .collect();
        name.push_str(&self.key);
        name
    }
}

struct Pending {
    strokes: Vec<Stroke>,
    focus: Option<FocusHandle>,
    generation: u64,
}

/// Unfinished chords. A key passes nested scopes from the inside out, so each scope
/// keeps its own strokes.
#[derive(Default)]
pub(super) struct Chords {
    scopes: HashMap<usize, Pending>,
    generation: u64,
    /// A scope waits on the key being dispatched. Outer scopes only record it.
    claimed: bool,
}

pub(super) enum Match {
    /// The strokes belong to no binding of this scope.
    None,
    /// More strokes are needed.
    Waiting,
    /// This binding is complete.
    Found(String),
}

impl Chords {
    /// The strokes of the longest unfinished chord.
    pub(super) fn names(&self) -> Vec<String> {
        self.scopes
            .values()
            .max_by_key(|pending| pending.strokes.len())
            .map(|pending| pending.strokes.iter().map(Stroke::name).collect())
            .unwrap_or_default()
    }

    /// Call before a key reaches any scope.
    pub(super) fn begin_key(&mut self) {
        self.claimed = false;
    }

    pub(super) fn claimed(&self) -> bool {
        self.claimed
    }

    /// Whether the key follows the strokes this scope saw under the same focus.
    fn continues<'a>(
        &self,
        scope: usize,
        stroke: &Stroke,
        focus: &Option<FocusHandle>,
        mut bindings: impl Iterator<Item = &'a String>,
    ) -> bool {
        self.scopes
            .get(&scope)
            .filter(|pending| pending.focus == *focus)
            .is_some_and(|pending| {
                let mut strokes = pending.strokes.clone();
                strokes.push(stroke.clone());
                bindings.any(|binding| {
                    let wanted: Vec<Stroke> = binding.split(' ').map(Stroke::parse).collect();
                    wanted.starts_with(&strokes)
                })
            })
    }

    fn advance<'a>(
        &mut self,
        scope: usize,
        stroke: Stroke,
        focus: Option<FocusHandle>,
        bindings: impl Iterator<Item = &'a String> + Clone,
    ) -> Match {
        let mut strokes = self
            .scopes
            .remove(&scope)
            .filter(|pending| pending.focus == focus)
            .map(|pending| pending.strokes)
            .unwrap_or_default();
        strokes.push(stroke);
        loop {
            let mut waiting = false;
            for binding in bindings.clone() {
                let wanted: Vec<Stroke> = binding.split(' ').map(Stroke::parse).collect();
                if wanted == strokes {
                    if self.claimed {
                        continue;
                    }
                    self.scopes.clear();
                    return Match::Found(binding.clone());
                }
                waiting |= wanted.starts_with(&strokes);
            }
            if waiting {
                self.claimed = true;
                self.generation += 1;
                let generation = self.generation;
                self.scopes.insert(
                    scope,
                    Pending {
                        strokes,
                        focus,
                        generation,
                    },
                );
                return Match::Waiting;
            }
            // A stroke that breaks a chord can still start another one.
            if strokes.len() == 1 {
                return Match::None;
            }
            strokes.drain(..strokes.len() - 1);
        }
    }

    fn expire(&mut self, scope: usize, generation: u64) -> bool {
        let old = self
            .scopes
            .get(&scope)
            .is_some_and(|pending| pending.generation == generation);
        old && self.scopes.remove(&scope).is_some()
    }
}

pub(super) fn press<'a>(
    view: &mut View,
    scope: usize,
    stroke: &Keystroke,
    bindings: impl Iterator<Item = &'a String> + Clone,
    window: &Window,
    cx: &mut Context<View>,
) -> Match {
    let stroke = Stroke::pressed(stroke);
    let focus = window.focused(cx);
    let chords = &mut view.services.chords;
    let before = chords.names();
    // A text field keeps what it can type, unless the key continues a chord.
    let typed = stroke.types()
        && window
            .context_stack()
            .iter()
            .any(|context| context.contains("TextInput"))
        && !chords.continues(scope, &stroke, &focus, bindings.clone());
    let found = if typed {
        chords.scopes.remove(&scope);
        Match::None
    } else {
        chords.advance(scope, stroke, focus, bindings)
    };
    if matches!(found, Match::Waiting) {
        let generation = chords.generation;
        cx.spawn(async move |view, cx| {
            cx.background_executor().timer(PATIENCE).await;
            // A closed window has no chord left to forget.
            let _ = view.update(cx, |view, cx| {
                if view.services.chords.expire(scope, generation) {
                    view.send_system("pending_keys", cx);
                }
            });
        })
        .detach();
    }
    if view.services.chords.names() != before {
        view.send_system("pending_keys", cx);
    }
    found
}
