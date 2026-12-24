use super::{image_cache::Limited, *};
use serde::Serialize;
use std::{
    cell::{Cell, RefCell},
    num::NonZeroUsize,
    path::PathBuf,
    rc::Rc,
};

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum Op {
    Load,
    LoadBytes,
    Remove,
    RemoveAsset,
    Clear,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Request {
    revision: u64,
    op: Op,
    path: Option<String>,
    bytes: Option<String>,
}

#[derive(Deserialize)]
struct Wire {
    owner: NonZeroUsize,
    revision: u64,
    commands: Vec<Request>,
    capacity: Option<usize>,
}

enum Action {
    Load(Resource),
    LoadBytes(Resource, std::sync::Arc<Image>),
    Remove(Resource),
    RemoveAsset(Resource),
    Clear,
}

pub(super) fn embedded(path: String) -> Result<Resource, &'static str> {
    let key = path
        .strip_prefix("memory:")
        .ok_or("invalid image asset key")?;
    if key.len() != 64
        || !key
            .bytes()
            .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
    {
        return Err("invalid image asset key");
    }
    Ok(Resource::Embedded(path.into()))
}

impl TryFrom<Request> for Action {
    type Error = &'static str;

    fn try_from(request: Request) -> Result<Self, Self::Error> {
        if !matches!(request.op, Op::LoadBytes) && request.bytes.is_some() {
            return Err("unexpected bytes in cache command");
        }
        match (request.op, request.path) {
            (Op::Clear, None) => Ok(Self::Clear),
            (_, None) => Err("invalid cache command arguments"),
            (op, Some(path)) => {
                if path.len() > 4096 || path.chars().any(char::is_control) || path.contains("://") {
                    return Err("invalid local image path");
                }
                if path.starts_with("memory:") {
                    let resource = embedded(path)?;
                    return match op {
                        Op::LoadBytes => {
                            let bytes = request.bytes.ok_or("missing image asset bytes")?;
                            Ok(Self::LoadBytes(resource, image_media::encoded(&bytes)?))
                        }
                        Op::Remove => Ok(Self::Remove(resource)),
                        _ => Err("invalid memory image operation"),
                    };
                }
                let path = PathBuf::from(path);
                if !path.is_absolute() {
                    return Err("image store requires an absolute path");
                }
                match op {
                    Op::Load => Ok(Self::Load(path.into())),
                    Op::Remove => Ok(Self::Remove(path.into())),
                    Op::RemoveAsset => Ok(Self::RemoveAsset(path.into())),
                    Op::LoadBytes | Op::Clear => Err("invalid cache command arguments"),
                }
            }
        }
    }
}

#[derive(Deserialize)]
#[serde(try_from = "Wire")]
pub(super) struct Store {
    owner: usize,
    capacity: Option<usize>,
    revision: u64,
    actions: Vec<(u64, Action)>,
}

impl TryFrom<Wire> for Store {
    type Error = &'static str;

    fn try_from(wire: Wire) -> Result<Self, Self::Error> {
        if wire.capacity.is_some_and(|n| !(1..=4096).contains(&n)) {
            return Err("invalid image store capacity");
        }
        if wire.commands.len() > 128 {
            return Err("too many image store commands");
        }
        let mut last = wire
            .revision
            .checked_sub(wire.commands.len() as u64)
            .ok_or("invalid image command revision")?;
        let mut actions = Vec::with_capacity(wire.commands.len());
        for request in wire.commands {
            last += 1;
            if request.revision != last {
                return Err("unexpected image command order");
            }
            actions.push((last, request.try_into()?));
        }
        Ok(Self {
            owner: wire.owner.get(),
            capacity: wire.capacity,
            revision: wire.revision,
            actions,
        })
    }
}

#[derive(Serialize, PartialEq)]
struct Entry {
    path: String,
    status: &'static str,
    error: Option<String>,
    #[serde(serialize_with = "image_provider::serialize_pixels")]
    pixels: Option<std::sync::Arc<RenderImage>>,
}

#[derive(Serialize, PartialEq)]
struct Snapshot {
    #[serde(skip)]
    revision: u64,
    count: usize,
    empty: bool,
    entries: Vec<Entry>,
}

struct Mounted {
    provider: Entity<Limited>,
    applied: Cell<u64>,
    previous: RefCell<Option<Snapshot>>,
}

impl Mounted {
    fn apply(&self, actions: &[(u64, Action)], window: &mut Window, cx: &mut App) {
        for (revision, action) in actions {
            if *revision <= self.applied.get() {
                continue;
            }
            match action {
                Action::Load(resource) => {
                    // This is the same provider used by descendant GPUI imgs.
                    // Pending/failed/ready outcomes are reported after layout.
                    let cache: AnyImageCache = self.provider.clone().into();
                    let _ = cache.load(resource, window, cx);
                    self.provider.update(cx, |provider, _| {
                        provider.requested.insert(resource.clone());
                    });
                }
                Action::LoadBytes(resource, bytes) => self.provider.update(cx, |provider, cx| {
                    let _ = provider.load_bytes(resource, bytes, window, cx);
                    provider.requested.insert(resource.clone());
                }),
                Action::Remove(resource) => self
                    .provider
                    .update(cx, |provider, cx| provider.remove(resource, window, cx)),
                Action::Clear => self
                    .provider
                    .update(cx, |provider, cx| provider.clear(window, cx)),
                Action::RemoveAsset(source) => {
                    ImageSource::Resource(source.clone()).remove_asset(cx);
                    image_cache::evict(source, window, cx);
                }
            }
            self.applied.set(*revision);
        }
    }

    fn read(&self, revision: u64, cx: &App) -> Result<Snapshot, String> {
        let provider = self.provider.read(cx);
        let cache = provider.cache.read(cx);
        let mut entries = Vec::with_capacity(provider.recent.len());
        let mut in_memory = 0;
        for resource in &provider.recent {
            let path = match resource {
                Resource::Path(path) => {
                    path.to_str().ok_or("invalid cached image path")?.to_owned()
                }
                Resource::Embedded(key) => {
                    in_memory += 1;
                    key.to_string()
                }
                Resource::Uri(_) => return Err("expected local image asset".into()),
            };
            let (status, error, pixels) = match provider
                .results
                .get(resource)
                .ok_or("missing native image result")?
            {
                None => ("loading", None, None),
                Some(Ok(image)) => (
                    "ready",
                    None,
                    provider.requested.contains(resource).then(|| image.clone()),
                ),
                Some(Err(error)) => ("failed", Some(error.clone()), None),
            };
            entries.push(Entry {
                path,
                status,
                error,
                pixels,
            });
        }
        let count = cache.len() + in_memory;
        if count != entries.len() {
            return Err("inconsistent native image store".into());
        }
        Ok(Snapshot {
            revision,
            count,
            empty: cache.is_empty() && in_memory == 0,
            entries,
        })
    }

    fn report(&self, revision: u64, cx: &App) -> Option<Result<String, String>> {
        let current = match self.read(revision, cx) {
            Ok(current) => current,
            Err(error) => return Some(Err(error)),
        };
        if self.previous.borrow().as_ref() == Some(&current) {
            return None;
        }
        let result = serde_json::to_string(&current).map_err(|e| e.to_string());
        self.previous.replace(Some(current));
        Some(result)
    }
}

impl Store {
    pub(super) fn scope(
        &self,
        capacity: usize,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> Div {
        div().image_cache(self.attach(capacity, window, cx))
    }

    pub(super) fn bind(&self, window: &mut Window, cx: &mut Context<View>) -> Entity<Limited> {
        self.attach(self.capacity.unwrap_or(4096), window, cx)
    }

    fn attach(
        &self,
        capacity: usize,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> Entity<Limited> {
        let owner = self.owner;
        let revision = self.revision;
        let state = window.use_keyed_state(("image-store", owner), cx, |_, cx| {
            Rc::new(Mounted {
                provider: Limited::new(capacity, cx),
                applied: Cell::new(0),
                previous: RefCell::new(None),
            })
        });
        let mounted = state.read(cx).clone();
        mounted.apply(&self.actions, window, cx);
        mounted
            .provider
            .update(cx, |provider, cx| provider.refresh(window, cx));
        let publish = cx.listener(move |view, message: &Result<String, String>, window, cx| {
            if view.failure.failed() {
                return;
            }
            let result = match message {
                Ok(json) => bridge().and_then(|module| {
                    module
                        .funcall::<_, _, Option<String>>(
                            "dispatch_image_store",
                            (view.route, owner, revision, json.as_str()),
                        )
                        .map_err(|e| e.to_string())
                }),
                Err(error) => Err(error.clone()),
            };
            interactive::finish(result, view, window, cx);
        });
        let provider = mounted.provider.clone();
        // Every consumer binds before child layout; report once the whole
        // frame has had a chance to request images, never inside paint.
        window.defer(cx, move |window, cx| {
            if let Some(report) = mounted.report(revision, cx) {
                publish(&report, window, cx);
            }
        });
        provider
    }
}
