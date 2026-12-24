use super::{Node, View, WindowGroup};
use gpui::{AnyElement, Context, SharedString, Window, prelude::*};
use gpui::{
    AnyImageCache, App, Entity, Image, ImageCache, ImageCacheError, ImageCacheProvider,
    RenderImage, Resource, RetainAllImageCache,
};
use serde::{Deserialize, Deserializer};
use std::{
    collections::{HashMap, HashSet, VecDeque},
    sync::Arc,
};

#[derive(Deserialize)]
pub struct Scope {
    #[serde(deserialize_with = "cache_key")]
    key: String,
    generation: u64,
    #[serde(default, deserialize_with = "capacity")]
    capacity: Option<usize>,
    store: Option<super::image_store::Store>,
    child: Box<Node>,
}

pub(super) fn cache_key<'de, D: Deserializer<'de>>(de: D) -> Result<String, D::Error> {
    let key = String::deserialize(de)?;
    if key.trim().is_empty() || key.len() > 128 || key.chars().any(char::is_control) {
        return Err(serde::de::Error::custom("invalid image cache key"));
    }
    Ok(key)
}

impl Scope {
    pub fn element(
        &self,
        route: u64,
        failure: &WindowGroup,
        window: &mut Window,
        cx: &mut Context<View>,
    ) -> AnyElement {
        if let Some(store) = &self.store {
            return store
                .scope(self.capacity.unwrap_or(4096), window, cx)
                .child(self.child.element(route, failure, window, cx))
                .into_any_element();
        }
        let id: SharedString = format!("gpui-rb:cache:{}:{}", self.generation, self.key).into();
        let element = match self.capacity {
            Some(limit) => {
                gpui::image_cache(Provider(format!("limited:{limit}:{id}").into(), limit))
            }
            None => gpui::image_cache(Retained(id)),
        };
        element
            .child(self.child.element(route, failure, window, cx))
            .into_any_element()
    }
}

#[derive(Default)]
struct CacheIndex {
    retained: Vec<gpui::WeakEntity<RetainAllImageCache>>,
    limited: Vec<gpui::WeakEntity<Limited>>,
}

impl gpui::Global for CacheIndex {}

pub(super) fn evict(source: &Resource, window: &mut Window, cx: &mut App) {
    let index = cx.default_global::<CacheIndex>();
    let retained: Vec<_> = index.retained.iter().filter_map(|e| e.upgrade()).collect();
    let limited: Vec<_> = index.limited.iter().filter_map(|e| e.upgrade()).collect();
    for entry in retained {
        entry.update(cx, |cache, cx| cache.remove(source, window, cx));
    }
    for entry in limited {
        entry.update(cx, |cache, cx| cache.remove(source, window, cx));
    }
}

pub(super) struct Retained(pub(super) SharedString);
impl ImageCacheProvider for Retained {
    fn provide(&mut self, window: &mut Window, cx: &mut App) -> AnyImageCache {
        retained(self.0.clone(), window, cx).into()
    }
}

pub(super) fn retained(
    id: SharedString,
    window: &mut Window,
    cx: &mut App,
) -> Entity<RetainAllImageCache> {
    window.with_global_id(id.into(), |id, window| {
        window.with_element_state::<Entity<RetainAllImageCache>, _>(id, |old, _| {
            let cache = old.unwrap_or_else(|| {
                let cache = RetainAllImageCache::new(cx);
                let entries = &mut cx.default_global::<CacheIndex>().retained;
                entries.retain(|entry| entry.upgrade().is_some());
                entries.push(cache.downgrade());
                cache
            });
            (cache.clone(), cache)
        })
    })
}

pub(super) struct Limited {
    pub(super) cache: Entity<RetainAllImageCache>,
    pub(super) recent: VecDeque<Resource>,
    pub(super) results: HashMap<Resource, Option<Result<Arc<RenderImage>, String>>>,
    pub(super) requested: HashSet<Resource>,
    capacity: usize,
}

impl Limited {
    pub(super) fn new(capacity: usize, cx: &mut App) -> Entity<Self> {
        let cache = RetainAllImageCache::new(cx);
        let entity = cx.new(|_| Self {
            cache,
            recent: VecDeque::new(),
            results: HashMap::new(),
            requested: HashSet::new(),
            capacity,
        });
        cx.observe_release(&entity, |provider, cx| provider.discard_results(None, cx))
            .detach();
        let entries = &mut cx.default_global::<CacheIndex>().limited;
        entries.retain(|entry| entry.upgrade().is_some());
        entries.push(entity.downgrade());
        entity
    }

    pub(super) fn remove(&mut self, source: &Resource, window: &mut Window, cx: &mut App) {
        self.recent.retain(|r| r != source);
        self.requested.remove(source);
        let result = self.results.remove(source);
        if matches!(source, Resource::Embedded(_)) {
            if let Some(Some(Ok(image))) = result {
                cx.drop_image(image, Some(window));
            }
        } else {
            self.cache
                .update(cx, |cache, cx| cache.remove(source, window, cx));
        }
    }

    // RetainAllImageCache owns file sprites. The provider owns decoded memory sprites.
    fn discard_results(&mut self, mut window: Option<&mut Window>, cx: &mut App) {
        for (source, result) in self.results.drain() {
            if let (Resource::Embedded(_), Some(Ok(image))) = (source, result) {
                cx.drop_image(image, window.as_deref_mut());
            }
        }
    }

    pub(super) fn clear(&mut self, window: &mut Window, cx: &mut App) {
        self.recent.clear();
        self.requested.clear();
        self.discard_results(Some(window), cx);
        self.cache.update(cx, |cache, cx| cache.clear(window, cx));
    }

    pub(super) fn load_bytes(
        &mut self,
        source: &Resource,
        image: &Image,
        window: &mut Window,
        cx: &mut App,
    ) -> Result<Arc<RenderImage>, String> {
        self.touch(source, window, cx);
        self.results
            .entry(source.clone())
            .or_default()
            .get_or_insert_with(|| super::image_provider::decode(image.bytes()))
            .clone()
    }

    fn touch(&mut self, source: &Resource, window: &mut Window, cx: &mut App) {
        if let Some(i) = self.recent.iter().position(|item| item == source) {
            self.recent.remove(i);
        } else if self.recent.len() == self.capacity {
            if let Some(old) = self.recent.pop_front() {
                self.remove(&old, window, cx);
            }
        }
        self.recent.push_back(source.clone());
    }

    pub(super) fn refresh(&mut self, window: &mut Window, cx: &mut App) {
        for (resource, status) in &mut self.results {
            if status.is_none() {
                *status = self
                    .cache
                    .update(cx, |cache, cx| cache.load(resource, window, cx))
                    .map(|result| result.map_err(|error| error.to_string()));
            }
        }
    }
}

impl ImageCache for Limited {
    fn load(
        &mut self,
        source: &Resource,
        window: &mut Window,
        cx: &mut App,
    ) -> Option<Result<Arc<RenderImage>, ImageCacheError>> {
        self.touch(source, window, cx);
        let result = self
            .cache
            .update(cx, |cache, cx| cache.load(source, window, cx));
        self.results.insert(
            source.clone(),
            result.clone().map(|r| r.map_err(|e| e.to_string())),
        );
        result
    }
}

struct Provider(SharedString, usize);
impl ImageCacheProvider for Provider {
    fn provide(&mut self, window: &mut Window, cx: &mut App) -> AnyImageCache {
        window
            .with_global_id(self.0.clone().into(), |id, window| {
                window.with_element_state::<Entity<Limited>, _>(id, |old, _| {
                    let cache = old.unwrap_or_else(|| Limited::new(self.1, cx));
                    (cache.clone(), cache)
                })
            })
            .into()
    }
}

fn capacity<'de, D: Deserializer<'de>>(de: D) -> Result<Option<usize>, D::Error> {
    let n = usize::deserialize(de)?;
    if !(1..=4096).contains(&n) {
        return Err(serde::de::Error::custom("expected capacity in 1..4096"));
    }
    Ok(Some(n))
}
