// Use the original press, not GPUI's drag-start cursor (already past its threshold).
#[derive(Clone, Copy)]
pub struct Anchor {
    position: i32,
    pointer: f32,
}

impl Anchor {
    pub fn new(position: i32, pointer: f32) -> Self {
        Self { position, pointer }
    }

    pub fn position(self, pointer: f32, min: i32, max: i32) -> i32 {
        let delta = (pointer - self.pointer).round() as i32;
        self.position.saturating_add(delta).clamp(min, max.max(min))
    }
}
