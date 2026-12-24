use super::*;

// Taffy 0.16 limits explicit grid tracks per axis. Reject silent clamping.
const MAX_TRACKS: u16 = 10_000;

#[derive(Clone, Copy, Deserialize)]
#[serde(try_from = "u16")]
pub(super) struct Tracks(u16);

impl TryFrom<u16> for Tracks {
    type Error = &'static str;

    fn try_from(value: u16) -> Result<Self, Self::Error> {
        if !(1..=MAX_TRACKS).contains(&value) {
            return Err("invalid grid track count");
        }
        Ok(Self(value))
    }
}

pub(super) fn container(columns: Option<Tracks>, rows: Option<Tracks>, gap: u16) -> Div {
    div()
        .grid()
        .grid_cols(columns.map_or(1, |n| n.0))
        .when_some(rows, |el, n| el.grid_rows(n.0))
        .gap(px(gap.into()))
}

#[derive(Deserialize)]
struct Fields {
    column_span: Option<Tracks>,
    column_start: Option<i16>,
    column_end: Option<i16>,
    row_span: Option<Tracks>,
    row_start: Option<i16>,
    row_end: Option<i16>,
}

#[derive(Deserialize)]
#[serde(try_from = "Fields")]
pub(super) struct Placement(Fields);

impl TryFrom<Fields> for Placement {
    type Error = &'static str;

    fn try_from(fields: Fields) -> Result<Self, Self::Error> {
        for (span, start, end) in [
            (fields.column_span, fields.column_start, fields.column_end),
            (fields.row_span, fields.row_start, fields.row_end),
        ] {
            // Zero is not a grid line. Negative lines count from the far edge.
            for line in [start, end].into_iter().flatten() {
                if !(1..=MAX_TRACKS + 1).contains(&line.unsigned_abs()) {
                    return Err("invalid grid line");
                }
            }
            if let (Some(first), Some(last)) = (start, end)
                && (span.is_some() || (first.signum() == last.signum() && first >= last))
            {
                return Err("invalid grid placement");
            }
        }
        Ok(Self(fields))
    }
}

impl Placement {
    pub(super) fn apply(&self, element: Div) -> Div {
        // GPUI's span setters replace both ends, so a fixed line must follow.
        element
            .when_some(self.0.column_span, |el, n| el.col_span(n.0))
            .when_some(self.0.column_start, |el, n| el.col_start(n))
            .when_some(self.0.column_end, |el, n| el.col_end(n))
            .when_some(self.0.row_span, |el, n| el.row_span(n.0))
            .when_some(self.0.row_start, |el, n| el.row_start(n))
            .when_some(self.0.row_end, |el, n| el.row_end(n))
    }
}
