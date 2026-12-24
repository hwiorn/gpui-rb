use super::*;

// AccessKit does not enable serde. Map the pinned names, not numeric discriminants.
// GPUI explicitly rejects GenericContainer.
fn role<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Role, D::Error> {
    let name = String::deserialize(d)?;
    match name.as_str() {
        "unknown" => Ok(Role::Unknown),
        "text_run" => Ok(Role::TextRun),
        "cell" => Ok(Role::Cell),
        "label" => Ok(Role::Label),
        "image" => Ok(Role::Image),
        "link" => Ok(Role::Link),
        "row" => Ok(Role::Row),
        "list_item" => Ok(Role::ListItem),
        "list_marker" => Ok(Role::ListMarker),
        "tree_item" => Ok(Role::TreeItem),
        "list_box_option" => Ok(Role::ListBoxOption),
        "menu_item" => Ok(Role::MenuItem),
        "menu_list_option" => Ok(Role::MenuListOption),
        "paragraph" => Ok(Role::Paragraph),
        "check_box" => Ok(Role::CheckBox),
        "radio_button" => Ok(Role::RadioButton),
        "text_input" => Ok(Role::TextInput),
        "button" => Ok(Role::Button),
        "default_button" => Ok(Role::DefaultButton),
        "pane" => Ok(Role::Pane),
        "row_header" => Ok(Role::RowHeader),
        "column_header" => Ok(Role::ColumnHeader),
        "row_group" => Ok(Role::RowGroup),
        "list" => Ok(Role::List),
        "table" => Ok(Role::Table),
        "layout_table_cell" => Ok(Role::LayoutTableCell),
        "layout_table_row" => Ok(Role::LayoutTableRow),
        "layout_table" => Ok(Role::LayoutTable),
        "switch" => Ok(Role::Switch),
        "menu" => Ok(Role::Menu),
        "multiline_text_input" => Ok(Role::MultilineTextInput),
        "search_input" => Ok(Role::SearchInput),
        "date_input" => Ok(Role::DateInput),
        "date_time_input" => Ok(Role::DateTimeInput),
        "week_input" => Ok(Role::WeekInput),
        "month_input" => Ok(Role::MonthInput),
        "time_input" => Ok(Role::TimeInput),
        "email_input" => Ok(Role::EmailInput),
        "number_input" => Ok(Role::NumberInput),
        "password_input" => Ok(Role::PasswordInput),
        "phone_number_input" => Ok(Role::PhoneNumberInput),
        "url_input" => Ok(Role::UrlInput),
        "abbr" => Ok(Role::Abbr),
        "alert" => Ok(Role::Alert),
        "alert_dialog" => Ok(Role::AlertDialog),
        "application" => Ok(Role::Application),
        "article" => Ok(Role::Article),
        "audio" => Ok(Role::Audio),
        "banner" => Ok(Role::Banner),
        "blockquote" => Ok(Role::Blockquote),
        "canvas" => Ok(Role::Canvas),
        "caption" => Ok(Role::Caption),
        "caret" => Ok(Role::Caret),
        "code" => Ok(Role::Code),
        "color_well" => Ok(Role::ColorWell),
        "combo_box" => Ok(Role::ComboBox),
        "editable_combo_box" => Ok(Role::EditableComboBox),
        "complementary" => Ok(Role::Complementary),
        "comment" => Ok(Role::Comment),
        "content_deletion" => Ok(Role::ContentDeletion),
        "content_insertion" => Ok(Role::ContentInsertion),
        "content_info" => Ok(Role::ContentInfo),
        "definition" => Ok(Role::Definition),
        "description_list" => Ok(Role::DescriptionList),
        "details" => Ok(Role::Details),
        "dialog" => Ok(Role::Dialog),
        "disclosure_triangle" => Ok(Role::DisclosureTriangle),
        "document" => Ok(Role::Document),
        "embedded_object" => Ok(Role::EmbeddedObject),
        "emphasis" => Ok(Role::Emphasis),
        "feed" => Ok(Role::Feed),
        "figure_caption" => Ok(Role::FigureCaption),
        "figure" => Ok(Role::Figure),
        "footer" => Ok(Role::Footer),
        "form" => Ok(Role::Form),
        "grid" => Ok(Role::Grid),
        "grid_cell" => Ok(Role::GridCell),
        "group" => Ok(Role::Group),
        "header" => Ok(Role::Header),
        "heading" => Ok(Role::Heading),
        "iframe" => Ok(Role::Iframe),
        "iframe_presentational" => Ok(Role::IframePresentational),
        "ime_candidate" => Ok(Role::ImeCandidate),
        "keyboard" => Ok(Role::Keyboard),
        "legend" => Ok(Role::Legend),
        "line_break" => Ok(Role::LineBreak),
        "list_box" => Ok(Role::ListBox),
        "log" => Ok(Role::Log),
        "main" => Ok(Role::Main),
        "mark" => Ok(Role::Mark),
        "marquee" => Ok(Role::Marquee),
        "math" => Ok(Role::Math),
        "menu_bar" => Ok(Role::MenuBar),
        "menu_item_check_box" => Ok(Role::MenuItemCheckBox),
        "menu_item_radio" => Ok(Role::MenuItemRadio),
        "menu_list_popup" => Ok(Role::MenuListPopup),
        "meter" => Ok(Role::Meter),
        "navigation" => Ok(Role::Navigation),
        "note" => Ok(Role::Note),
        "plugin_object" => Ok(Role::PluginObject),
        "progress_indicator" => Ok(Role::ProgressIndicator),
        "radio_group" => Ok(Role::RadioGroup),
        "region" => Ok(Role::Region),
        "root_web_area" => Ok(Role::RootWebArea),
        "ruby" => Ok(Role::Ruby),
        "ruby_annotation" => Ok(Role::RubyAnnotation),
        "scroll_bar" => Ok(Role::ScrollBar),
        "scroll_view" => Ok(Role::ScrollView),
        "search" => Ok(Role::Search),
        "section" => Ok(Role::Section),
        "section_footer" => Ok(Role::SectionFooter),
        "section_header" => Ok(Role::SectionHeader),
        "slider" => Ok(Role::Slider),
        "spin_button" => Ok(Role::SpinButton),
        "splitter" => Ok(Role::Splitter),
        "status" => Ok(Role::Status),
        "strong" => Ok(Role::Strong),
        "suggestion" => Ok(Role::Suggestion),
        "svg_root" => Ok(Role::SvgRoot),
        "tab" => Ok(Role::Tab),
        "tab_list" => Ok(Role::TabList),
        "tab_panel" => Ok(Role::TabPanel),
        "term" => Ok(Role::Term),
        "time" => Ok(Role::Time),
        "timer" => Ok(Role::Timer),
        "title_bar" => Ok(Role::TitleBar),
        "toolbar" => Ok(Role::Toolbar),
        "tooltip" => Ok(Role::Tooltip),
        "tree" => Ok(Role::Tree),
        "tree_grid" => Ok(Role::TreeGrid),
        "video" => Ok(Role::Video),
        "web_view" => Ok(Role::WebView),
        "window" => Ok(Role::Window),
        "pdf_actionable_highlight" => Ok(Role::PdfActionableHighlight),
        "pdf_root" => Ok(Role::PdfRoot),
        "graphics_document" => Ok(Role::GraphicsDocument),
        "graphics_object" => Ok(Role::GraphicsObject),
        "graphics_symbol" => Ok(Role::GraphicsSymbol),
        "doc_abstract" => Ok(Role::DocAbstract),
        "doc_acknowledgements" => Ok(Role::DocAcknowledgements),
        "doc_afterword" => Ok(Role::DocAfterword),
        "doc_appendix" => Ok(Role::DocAppendix),
        "doc_back_link" => Ok(Role::DocBackLink),
        "doc_biblio_entry" => Ok(Role::DocBiblioEntry),
        "doc_bibliography" => Ok(Role::DocBibliography),
        "doc_biblio_ref" => Ok(Role::DocBiblioRef),
        "doc_chapter" => Ok(Role::DocChapter),
        "doc_colophon" => Ok(Role::DocColophon),
        "doc_conclusion" => Ok(Role::DocConclusion),
        "doc_cover" => Ok(Role::DocCover),
        "doc_credit" => Ok(Role::DocCredit),
        "doc_credits" => Ok(Role::DocCredits),
        "doc_dedication" => Ok(Role::DocDedication),
        "doc_endnote" => Ok(Role::DocEndnote),
        "doc_endnotes" => Ok(Role::DocEndnotes),
        "doc_epigraph" => Ok(Role::DocEpigraph),
        "doc_epilogue" => Ok(Role::DocEpilogue),
        "doc_errata" => Ok(Role::DocErrata),
        "doc_example" => Ok(Role::DocExample),
        "doc_footnote" => Ok(Role::DocFootnote),
        "doc_foreword" => Ok(Role::DocForeword),
        "doc_glossary" => Ok(Role::DocGlossary),
        "doc_gloss_ref" => Ok(Role::DocGlossRef),
        "doc_index" => Ok(Role::DocIndex),
        "doc_introduction" => Ok(Role::DocIntroduction),
        "doc_note_ref" => Ok(Role::DocNoteRef),
        "doc_notice" => Ok(Role::DocNotice),
        "doc_page_break" => Ok(Role::DocPageBreak),
        "doc_page_footer" => Ok(Role::DocPageFooter),
        "doc_page_header" => Ok(Role::DocPageHeader),
        "doc_page_list" => Ok(Role::DocPageList),
        "doc_part" => Ok(Role::DocPart),
        "doc_preface" => Ok(Role::DocPreface),
        "doc_prologue" => Ok(Role::DocPrologue),
        "doc_pullquote" => Ok(Role::DocPullquote),
        "doc_qna" => Ok(Role::DocQna),
        "doc_subtitle" => Ok(Role::DocSubtitle),
        "doc_tip" => Ok(Role::DocTip),
        "doc_toc" => Ok(Role::DocToc),
        "list_grid" => Ok(Role::ListGrid),
        "terminal" => Ok(Role::Terminal),
        _ => Err(serde::de::Error::custom("invalid accessible role")),
    }
}
fn action<'de, D: serde::Deserializer<'de>>(d: D) -> Result<AccessibleAction, D::Error> {
    let name = String::deserialize(d)?;
    match name.as_str() {
        "click" => Ok(AccessibleAction::Click),
        "focus" => Ok(AccessibleAction::Focus),
        "blur" => Ok(AccessibleAction::Blur),
        "collapse" => Ok(AccessibleAction::Collapse),
        "expand" => Ok(AccessibleAction::Expand),
        "custom_action" => Ok(AccessibleAction::CustomAction),
        "decrement" => Ok(AccessibleAction::Decrement),
        "increment" => Ok(AccessibleAction::Increment),
        "hide_tooltip" => Ok(AccessibleAction::HideTooltip),
        "show_tooltip" => Ok(AccessibleAction::ShowTooltip),
        "replace_selected_text" => Ok(AccessibleAction::ReplaceSelectedText),
        "scroll_down" => Ok(AccessibleAction::ScrollDown),
        "scroll_left" => Ok(AccessibleAction::ScrollLeft),
        "scroll_right" => Ok(AccessibleAction::ScrollRight),
        "scroll_up" => Ok(AccessibleAction::ScrollUp),
        "scroll_into_view" => Ok(AccessibleAction::ScrollIntoView),
        "scroll_to_point" => Ok(AccessibleAction::ScrollToPoint),
        "set_scroll_offset" => Ok(AccessibleAction::SetScrollOffset),
        "set_text_selection" => Ok(AccessibleAction::SetTextSelection),
        "set_sequential_focus_navigation_starting_point" => {
            Ok(AccessibleAction::SetSequentialFocusNavigationStartingPoint)
        }
        "set_value" => Ok(AccessibleAction::SetValue),
        "show_context_menu" => Ok(AccessibleAction::ShowContextMenu),
        _ => Err(serde::de::Error::custom("invalid accessible action")),
    }
}

#[derive(Clone, Deserialize)]
#[serde(untagged)]
enum Value {
    Text(String),
    Spin(f64),
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Axis {
    Horizontal,
    Vertical,
}
impl From<Axis> for Orientation {
    fn from(axis: Axis) -> Self {
        match axis {
            Axis::Horizontal => Self::Horizontal,
            Axis::Vertical => Self::Vertical,
        }
    }
}
#[derive(Clone, Copy, Deserialize)]
#[serde(untagged)]
enum Toggle {
    Checked(bool),
    Mixed(Mixed),
}
#[derive(Clone, Copy, Deserialize)]
enum Mixed {
    #[serde(rename = "mixed")]
    Mixed,
}
impl From<Toggle> for Toggled {
    fn from(toggle: Toggle) -> Self {
        match toggle {
            Toggle::Checked(true) => Self::True,
            Toggle::Checked(false) => Self::False,
            Toggle::Mixed(_) => Self::Mixed,
        }
    }
}

#[derive(Clone, Copy, Deserialize, Hash, Eq, PartialEq)]
struct ActionKey(#[serde(deserialize_with = "action")] AccessibleAction);

#[derive(Deserialize)]
#[serde(untagged)]
pub(super) enum Identity {
    Position(usize),
    Author(String),
}

impl Identity {
    pub(super) fn element_id(&self) -> ElementId {
        match self {
            Self::Position(index) => ("accessible", *index).into(),
            Self::Author(id) => SharedString::from(format!("accessible:{id}")).into(),
        }
    }
}

#[derive(Clone, Deserialize)]
#[serde(try_from = "Spec")]
pub(super) struct Semantics(Spec);

#[derive(Clone, Deserialize)]
struct Spec {
    parent: Option<usize>,
    active_child: Option<String>,
    #[serde(deserialize_with = "role")]
    role: Role,
    #[serde(default)]
    disabled: bool,
    active_descendant: Option<bool>,
    value: Option<Value>,
    #[serde(default)]
    children: Vec<Self>,
    #[serde(default)]
    actions: std::collections::HashMap<ActionKey, usize>,
    increment: Option<usize>,
    decrement: Option<usize>,
    id: Option<String>,
    label: Option<String>,
    description: Option<String>,
    keyshortcuts: Option<String>,
    placeholder: Option<String>,
    selected: Option<bool>,
    expanded: Option<bool>,
    toggled: Option<Toggle>,
    numeric_value: Option<f64>,
    min: Option<f64>,
    max: Option<f64>,
    step: Option<f64>,
    orientation: Option<Axis>,
    level: Option<usize>,
    position_in_set: Option<usize>,
    size_of_set: Option<usize>,
    row_index: Option<usize>,
    column_index: Option<usize>,
    row_count: Option<usize>,
    column_count: Option<usize>,
}
fn action_data(data: Option<&accesskit::ActionData>) -> String {
    use accesskit::ActionData::*;
    use serde_json::json;
    let kind = match data {
        None => "none",
        Some(CustomAction(_)) => "custom_action",
        Some(Value(_)) => "value",
        Some(NumericValue(_)) => "numeric_value",
        Some(ScrollUnit(_)) => "scroll_unit",
        Some(ScrollHint(_)) => "scroll_hint",
        Some(ScrollToPoint(_)) => "scroll_to_point",
        Some(SetScrollOffset(_)) => "set_scroll_offset",
        Some(SetTextSelection(_)) => "set_text_selection",
    };
    let payload = match data {
        None => json!(null),
        Some(CustomAction(id)) => json!(id),
        Some(Value(text)) => json!(text),
        Some(NumericValue(value)) => json!(value),
        Some(ScrollUnit(unit)) => json!(match unit {
            accesskit::ScrollUnit::Item => "item",
            accesskit::ScrollUnit::Page => "page",
        }),
        Some(ScrollHint(hint)) => json!(match hint {
            accesskit::ScrollHint::TopLeft => "top_left",
            accesskit::ScrollHint::TopEdge => "top_edge",
            accesskit::ScrollHint::BottomEdge => "bottom_edge",
            accesskit::ScrollHint::LeftEdge => "left_edge",
            accesskit::ScrollHint::RightEdge => "right_edge",
            accesskit::ScrollHint::BottomRight => "bottom_right",
        }),
        Some(ScrollToPoint(point) | SetScrollOffset(point)) => json!([point.x, point.y]),
        Some(SetTextSelection(selection)) => json!([
            [selection.anchor.node.0, selection.anchor.character_index],
            [selection.focus.node.0, selection.focus.character_index],
        ]),
    };
    json!({"kind": kind, "data": payload}).to_string()
}

impl TryFrom<Spec> for Semantics {
    type Error = &'static str;

    fn try_from(mut spec: Spec) -> Result<Self, Self::Error> {
        spec.normalize()?;
        Ok(Self(spec))
    }
}

impl Semantics {
    pub(super) fn apply(
        &self,
        element: Stateful<Div>,
        disabled: bool,
        cx: &Context<View>,
    ) -> Stateful<Div> {
        self.0.apply(element, disabled, cx)
    }
}

impl Spec {
    fn normalize(&mut self) -> Result<(), &'static str> {
        const MAX_NODES: usize = 65_536;
        self.validate()?;
        if self.parent.is_some() || self.children.len() >= MAX_NODES {
            return Err("invalid accessibility root or node count");
        }
        // Legacy shallow frames omit parent indices. Normalize once so neither
        // rendering nor cloning a decoded tree requires recursive traversal.
        let flat = self
            .children
            .first()
            .is_some_and(|child| child.parent.is_some());
        if !flat {
            let mut queue: std::collections::VecDeque<_> = std::mem::take(&mut self.children)
                .into_iter()
                .map(|child| (0, child))
                .collect();
            while let Some((parent, mut child)) = queue.pop_front() {
                if child.parent.is_some()
                    || self.children.len() + queue.len() + child.children.len() + 2 > MAX_NODES
                {
                    return Err("mixed accessibility encoding or node count exceeded");
                }
                child.parent = Some(parent);
                let index = self.children.len() + 1;
                queue.extend(
                    std::mem::take(&mut child.children)
                        .into_iter()
                        .map(|item| (index, item)),
                );
                self.children.push(child);
            }
        }
        let mut keys = std::collections::HashSet::new();
        let mut active = std::collections::HashSet::new();
        if let Some(id) = self.active_child.as_deref() {
            active.insert((0, id));
        }
        for (index, child) in self.children.iter().enumerate() {
            child.validate()?;
            let parent = child.parent.ok_or("missing synthetic parent")?;
            let key = child.id.as_deref().ok_or("missing synthetic node ID")?;
            // Each row points only to a preceding row, or to the real root at 0.
            if parent > index
                || !child.children.is_empty()
                || !keys.insert((parent, key))
                || child.active_descendant == Some(true)
                || child.increment.is_some()
                || child.decrement.is_some()
            {
                return Err("invalid synthetic parent, sibling ID or property");
            }
            if !child.disabled {
                active.remove(&(parent, key));
            }
            if let Some(id) = child.active_child.as_deref() {
                active.insert((index + 1, id));
            }
        }
        if !active.is_empty() {
            return Err("active_child must name an enabled synthetic child");
        }
        Ok(())
    }

    fn validate(&self) -> Result<(), &'static str> {
        let numeric = match &self.value {
            Some(Value::Spin(value)) => Some(*value),
            Some(Value::Text(text)) if text.contains('\0') => {
                return Err("invalid accessible value");
            }
            _ => self.numeric_value,
        };
        if self.min.zip(self.max).is_some_and(|(min, max)| min > max)
            || self.step.is_some_and(|step| step <= 0.)
            || numeric.zip(self.min).is_some_and(|(n, min)| n < min)
            || numeric.zip(self.max).is_some_and(|(n, max)| n > max)
            || self.level == Some(0)
            || self.position_in_set == Some(0)
            || self
                .position_in_set
                .zip(self.size_of_set)
                .is_some_and(|(position, size)| position > size)
        {
            return Err("invalid accessibility range");
        }
        if self.id.as_deref() == Some("")
            || [
                &self.id,
                &self.label,
                &self.description,
                &self.keyshortcuts,
                &self.placeholder,
            ]
            .into_iter()
            .flatten()
            .any(|text| text.contains('\0'))
        {
            return Err("invalid accessible text");
        }
        Ok(())
    }

    fn virtual_node(&self) -> accesskit::Node {
        let mut node = accesskit::Node::new(self.role);
        if let Some(v) = self.id.clone() {
            node.set_author_id(v);
        }
        if let Some(v) = self.label.clone() {
            node.set_label(v);
        }
        if let Some(v) = self.description.clone() {
            node.set_description(v);
        }
        if let Some(v) = self.keyshortcuts.clone() {
            node.set_keyboard_shortcut(v);
        }
        if let Some(v) = self.placeholder.clone() {
            node.set_placeholder(v);
        }
        if let Some(v) = self.selected {
            node.set_selected(v);
        }
        if let Some(v) = self.expanded {
            node.set_expanded(v);
        }
        if let Some(v) = self.toggled {
            node.set_toggled(v.into());
        }
        if let Some(v) = self.numeric_value {
            node.set_numeric_value(v);
        }
        if let Some(v) = self.min {
            node.set_min_numeric_value(v);
        }
        if let Some(v) = self.max {
            node.set_max_numeric_value(v);
        }
        if let Some(v) = self.step {
            node.set_numeric_value_step(v);
        }
        if let Some(v) = self.orientation {
            node.set_orientation(v.into());
        }
        if let Some(v) = self.level {
            node.set_level(v);
        }
        if let Some(v) = self.position_in_set {
            node.set_position_in_set(v);
        }
        if let Some(v) = self.size_of_set {
            node.set_size_of_set(v);
        }
        if let Some(v) = self.row_index {
            node.set_row_index(v);
        }
        if let Some(v) = self.column_index {
            node.set_column_index(v);
        }
        if let Some(v) = self.row_count {
            node.set_row_count(v);
        }
        if let Some(v) = self.column_count {
            node.set_column_count(v);
        }

        if let Some(Value::Text(text)) = &self.value {
            node.set_value(text.clone());
        }
        node
    }
    fn apply(&self, element: Stateful<Div>, disabled: bool, cx: &Context<View>) -> Stateful<Div> {
        let disabled = disabled || self.disabled;
        let mut element = element
            .role(self.role)
            .when(self.active_descendant == Some(true), |e| {
                e.aria_active_descendant()
            })
            .when_some(self.value.clone(), |e, v| match v {
                Value::Text(t) => e.aria_value(t),
                Value::Spin(n) => e.aria_numeric_value(n),
            })
            .when_some(self.id.clone(), |e, v| e.accessibility_id(v))
            .when_some(self.label.clone(), |e, v| e.aria_label(v))
            .when_some(self.description.clone(), |e, v| e.aria_description(v))
            .when_some(self.keyshortcuts.clone(), |e, v| e.aria_keyshortcuts(v))
            .when_some(self.placeholder.clone(), |e, v| e.aria_placeholder(v))
            .when_some(self.selected, |e, v| e.aria_selected(v))
            .when_some(self.expanded, |e, v| e.aria_expanded(v))
            .when_some(self.toggled, |e, v| e.aria_toggled(v.into()))
            .when_some(self.numeric_value, |e, v| e.aria_numeric_value(v))
            .when_some(self.min, |e, v| e.aria_min_numeric_value(v))
            .when_some(self.max, |e, v| e.aria_max_numeric_value(v))
            .when_some(self.step, |e, v| e.aria_numeric_value_step(v))
            .when_some(self.orientation, |e, v| e.aria_orientation(v.into()))
            .when_some(self.level, |e, v| e.aria_level(v))
            .when_some(self.position_in_set, |e, v| e.aria_position_in_set(v))
            .when_some(self.size_of_set, |e, v| e.aria_size_of_set(v))
            .when_some(self.row_index, |e, v| e.aria_row_index(v))
            .when_some(self.column_index, |e, v| e.aria_column_index(v))
            .when_some(self.row_count, |e, v| e.aria_row_count(v))
            .when_some(self.column_count, |e, v| e.aria_column_count(v));
        if disabled || !self.children.is_empty() {
            let children = self.children.clone();
            let active = self.active_child.clone();
            let actions = std::rc::Rc::new(std::cell::RefCell::new(Vec::new()));
            let pending = actions.clone();
            element = element.a11y_synthetic_children(move |builder| {
                if disabled {
                    builder.parent_node().set_disabled();
                }
                if children.is_empty() {
                    return;
                }
                // push_child adds each registered node directly to the real parent.
                // Retain its rendered children, then link each virtual subtree exactly once.
                let mut roots = builder.parent_node().children().to_vec();
                let mut nodes: Vec<(accesskit::NodeId, accesskit::Node, bool)> =
                    Vec::with_capacity(children.len());
                for child in &children {
                    let parent = child.parent.unwrap_or(0);
                    let ancestor = parent.checked_sub(1).map(|i| nodes[i].0);
                    let id = builder.synthetic_node_id((ancestor, child.id.as_deref()));
                    let mut node = child.virtual_node();
                    let inherited = if parent == 0 {
                        if !disabled && active == child.id {
                            builder.parent_node().set_active_descendant(id);
                        }
                        roots.push(id);
                        disabled
                    } else {
                        let (_, ancestor, disabled) = &mut nodes[parent - 1];
                        if !*disabled && children[parent - 1].active_child == child.id {
                            ancestor.set_active_descendant(id);
                        }
                        ancestor.push_child(id);
                        *disabled
                    };
                    let blocked = inherited || child.disabled;
                    if blocked {
                        node.set_disabled();
                    } else {
                        for key in child.actions.keys() {
                            node.add_action(key.0);
                        }
                    }
                    nodes.push((id, node, blocked));
                }
                for ((id, node, blocked), child) in nodes.into_iter().zip(children) {
                    if builder.push_child(id, node) && !blocked {
                        pending.borrow_mut().extend(
                            child
                                .actions
                                .into_iter()
                                .map(|(action, token)| (id, action.0, token)),
                        );
                    }
                }
                builder.parent_node().set_children(roots);
            });
            if !disabled && self.children.iter().any(|child| !child.actions.is_empty()) {
                let owner = cx.entity().downgrade();
                // Paint receives Window after prepaint allocates synthetic IDs.
                // This absolute hook paints no primitives and occupies no layout space.
                element = element.child(
                    canvas(
                        |_, _, _| (),
                        move |_, _, window, _| {
                            for (node, action, token) in actions.take() {
                                window.on_a11y_action(node, action, listener(owner.clone(), token));
                            }
                        },
                    )
                    .absolute()
                    .size(px(0.)),
                );
            }
        }
        if disabled {
            return element;
        }
        let mut actions = self.actions.clone();
        if let Some(id) = self.increment {
            actions.insert(ActionKey(AccessibleAction::Increment), id);
        }
        if let Some(id) = self.decrement {
            actions.insert(ActionKey(AccessibleAction::Decrement), id);
        }
        for (ActionKey(action), id) in actions {
            element = element.on_a11y_action(action, listener(cx.entity().downgrade(), id));
        }
        element
    }
}

pub(super) fn listener(
    owner: WeakEntity<View>,
    id: usize,
) -> impl FnMut(Option<&accesskit::ActionData>, &mut Window, &mut App) {
    move |data, window, cx| {
        if let Some(view) = owner.upgrade() {
            view.update(cx, |view, cx| {
                if view.failure.failed() {
                    return;
                }
                let result = bridge().and_then(|module| {
                    module
                        .funcall::<_, _, Option<String>>(
                            "dispatch_accessibility",
                            (view.route, id, action_data(data)),
                        )
                        .map_err(|e| e.to_string())
                });
                interactive::finish(result, view, window, cx);
            });
        }
    }
}
