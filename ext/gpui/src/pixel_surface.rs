use super::{WindowGroup, image_media::Fit};
use gpui::{AnyElement, Window, prelude::*, px};
use magnus::{Error, RModule, RString, Ruby, Value, function, prelude::*};
use serde::Deserialize;
use std::{
    cell::RefCell,
    collections::HashMap,
    sync::atomic::{AtomicU64, Ordering},
};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Wire {
    width: usize,
    height: usize,
    nv12: Option<String>,
    native_buffer: Option<u64>,
    #[serde(default)]
    fit: Fit,
    size: Option<[u16; 2]>,
}

#[derive(Deserialize)]
#[serde(try_from = "Wire")]
pub struct PixelSurface {
    width: usize,
    height: usize,
    buffer: backend::Buffer,
    fit: Fit,
}

fn plane_size(width: usize, height: usize) -> Result<usize, &'static str> {
    if ![width, height]
        .into_iter()
        .all(|n| (2..=16_384).contains(&n) && n.is_multiple_of(2))
        || width * height > 8192 * 4320
    {
        return Err("invalid NV12 surface dimensions");
    }
    Ok(width * height)
}

struct Retained {
    width: usize,
    height: usize,
    buffer: backend::Buffer,
}

// CoreVideo references stay on the originating thread. A process-wide sequence
// prevents a token from ever aliasing a different thread's active frame.
thread_local! {
    static RETAINED: RefCell<HashMap<u64, Retained>> = RefCell::new(HashMap::new());
}
static NEXT_BUFFER: AtomicU64 = AtomicU64::new(1);

struct Lease(u64);

impl Drop for Lease {
    fn drop(&mut self) {
        RETAINED.with(|entries| entries.borrow_mut().remove(&self.0));
    }
}

fn with_surface(ruby: &Ruby, width: usize, height: usize, bytes: RString) -> Result<Value, Error> {
    let area = plane_size(width, height).map_err(|s| Error::new(ruby.exception_arg_error(), s))?;
    if bytes.len() != area * 3 / 2 {
        return Err(Error::new(
            ruby.exception_arg_error(),
            "invalid NV12 surface data",
        ));
    }
    let buffer = {
        // SAFETY: the GVL stays held. Neither backend calls Ruby or retains
        // these slices; each copies into its own backing allocation before yield.
        let (y, cbcr) = unsafe { bytes.as_slice() }.split_at(area);
        backend::make(width, height, y, cbcr)
    }
    .map_err(|s| Error::new(ruby.exception_runtime_error(), s))?;
    let id = NEXT_BUFFER
        .try_update(Ordering::Relaxed, Ordering::Relaxed, |n| n.checked_add(1))
        .map_err(|_| {
            Error::new(
                ruby.exception_runtime_error(),
                "surface identifier exhausted",
            )
        })?;
    RETAINED.with(|entries| {
        entries.borrow_mut().insert(
            id,
            Retained {
                width,
                height,
                buffer,
            },
        );
    });
    let lease = Lease(id);
    ruby.yield_value(lease.0)
}

pub(super) fn register(module: RModule) -> Result<(), Error> {
    module.define_singleton_method("native_with_surface", function!(with_surface, 3))?;
    module.funcall::<_, _, Value>("private_class_method", ("native_with_surface",))?;
    Ok(())
}

impl TryFrom<Wire> for PixelSurface {
    type Error = String;

    fn try_from(wire: Wire) -> Result<Self, String> {
        let Wire {
            width,
            height,
            nv12,
            native_buffer,
            fit,
            size,
        } = wire;
        let area = plane_size(width, height)?;
        let [w, h] = size.unwrap_or([width as u16, height as u16]);
        if w == 0 || h == 0 {
            return Err("empty display size".into());
        }
        let buffer = match (nv12, native_buffer) {
            (None, Some(id)) => RETAINED.with(|entries| {
                entries
                    .borrow()
                    .get(&id)
                    .filter(|entry| entry.width == width && entry.height == height)
                    .map(|entry| entry.buffer.clone())
                    .ok_or("invalid or expired native surface")
            })?,
            (Some(nv12), None) => {
                if nv12.len() != area * 3 || !nv12.bytes().all(|b| b.is_ascii_hexdigit()) {
                    return Err("invalid NV12 surface data".into());
                }
                let mut bytes = Vec::with_capacity(nv12.len() / 2);
                for i in (0..nv12.len()).step_by(2) {
                    bytes.push(
                        u8::from_str_radix(&nv12[i..i + 2], 16).map_err(|_| "invalid NV12 byte")?,
                    );
                }
                let (y, cbcr) = bytes.split_at(area);
                backend::make(width, height, y, cbcr)?
            }
            _ => return Err("expected exactly one surface source".into()),
        };
        Ok(Self {
            width: w as usize,
            height: h as usize,
            fit,
            buffer,
        })
    }
}

impl PixelSurface {
    pub fn element(&self, _window: &mut Window, _failure: &WindowGroup) -> AnyElement {
        #[cfg(all(target_os = "macos", feature = "host-windows"))]
        let visual = gpui::surface(self.buffer.clone());

        #[cfg(not(all(target_os = "macos", feature = "host-windows")))]
        let visual = {
            let failure = _failure.clone();
            let image = self.buffer.clone();
            _window.on_next_frame(move |window, cx| {
                if let Err(error) = window.drop_image(image) {
                    failure.fail(error.to_string(), cx);
                }
            });
            gpui::img(self.buffer.clone())
        };

        visual
            .object_fit(self.fit.into())
            .w(px(self.width as f32))
            .h(px(self.height as f32))
            .flex_none()
            .into_any_element()
    }
}

#[cfg(all(target_os = "macos", feature = "host-windows"))]
mod backend {
    use objc2_core_foundation::{CFDictionary, CFRetained, CFType};
    use objc2_core_video::{
        CVPixelBuffer, CVPixelBufferCreate, CVPixelBufferGetBaseAddressOfPlane,
        CVPixelBufferGetBytesPerRowOfPlane, CVPixelBufferGetHeightOfPlane,
        CVPixelBufferGetPlaneCount, CVPixelBufferGetWidthOfPlane, CVPixelBufferLockBaseAddress,
        CVPixelBufferLockFlags, CVPixelBufferUnlockBaseAddress,
        kCVPixelBufferIOSurfacePropertiesKey, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        kCVReturnSuccess,
    };
    use std::ptr::{self, NonNull};

    pub(super) type Buffer = CFRetained<CVPixelBuffer>;

    pub(super) fn make(
        width: usize,
        height: usize,
        y: &[u8],
        cbcr: &[u8],
    ) -> Result<Buffer, String> {
        // SAFETY: CoreVideo exports this constant CFString for the lifetime of the process.
        let key = unsafe { kCVPixelBufferIOSurfacePropertiesKey };
        let attributes =
            CFDictionary::from_slices(&[key], &[&*CFDictionary::<CFType, CFType>::empty()]);
        let mut raw = ptr::null_mut();
        // SAFETY: The IOSurface property is a CFDictionary and the out-parameter lives through the call.
        let status = unsafe {
            CVPixelBufferCreate(
                None,
                width,
                height,
                kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                Some(attributes.as_opaque()),
                NonNull::from(&mut raw),
            )
        };
        if status != kCVReturnSuccess {
            return Err(format!("CVPixelBufferCreate failed ({status})"));
        }
        let raw = NonNull::new(raw).ok_or("missing CoreVideo pixel buffer")?;
        // SAFETY: A successful Create transfers one retained reference to the caller.
        let buffer = unsafe { CFRetained::from_raw(raw) };
        if CVPixelBufferGetPlaneCount(&buffer) != 2 {
            return Err("expected a two-plane NV12 pixel buffer".into());
        }
        let flags = CVPixelBufferLockFlags::empty();
        // SAFETY: This newly allocated buffer is not yet shared with GPUI.
        let status = unsafe { CVPixelBufferLockBaseAddress(&buffer, flags) };
        if status != kCVReturnSuccess {
            return Err(format!("CVPixelBufferLockBaseAddress failed ({status})"));
        }
        // Always unlock, including when CoreVideo returns an unexpected plane layout.
        let copied = copy_plane(&buffer, 0, width, height, y)
            .and_then(|()| copy_plane(&buffer, 1, width, height / 2, cbcr));
        // SAFETY: Matches the successful lock above with the same flags.
        let status = unsafe { CVPixelBufferUnlockBaseAddress(&buffer, flags) };
        if status != kCVReturnSuccess {
            return Err(format!("CVPixelBufferUnlockBaseAddress failed ({status})"));
        }
        copied?;
        Ok(buffer)
    }

    fn copy_plane(
        buffer: &CVPixelBuffer,
        plane: usize,
        width: usize,
        rows: usize,
        source: &[u8],
    ) -> Result<(), String> {
        // CbCr has half as many samples but each sample is two bytes.
        let samples = if plane == 0 { width } else { width / 2 };
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane);
        if CVPixelBufferGetWidthOfPlane(buffer, plane) != samples
            || CVPixelBufferGetHeightOfPlane(buffer, plane) != rows
            || stride < width
            || stride
                .checked_mul(rows)
                .is_none_or(|size| size > isize::MAX as usize)
            || source.len() != width * rows
        {
            return Err(format!("invalid CoreVideo layout for plane {plane}"));
        }
        let dst = NonNull::new(CVPixelBufferGetBaseAddressOfPlane(buffer, plane).cast::<u8>())
            .ok_or("missing CoreVideo plane address")?;
        for (row, bytes) in source.chunks_exact(width).enumerate() {
            // SAFETY: The two planes were checked and locked before this call. Each active row
            // fits the checked CoreVideo stride, and the separate Rust input cannot overlap it.
            unsafe {
                ptr::copy_nonoverlapping(bytes.as_ptr(), dst.as_ptr().add(row * stride), width)
            };
        }
        Ok(())
    }
}

// Use the same portable path on non-Apple hosts and in the in-memory test driver.
#[cfg(not(all(target_os = "macos", feature = "host-windows")))]
mod backend {
    use gpui::RenderImage;
    use image::{Frame, Rgba, RgbaImage};
    use std::sync::Arc;

    pub(super) type Buffer = Arc<RenderImage>;

    pub(super) fn make(
        width: usize,
        height: usize,
        y: &[u8],
        cbcr: &[u8],
    ) -> Result<Buffer, String> {
        let image = RgbaImage::from_fn(width as u32, height as u32, |x, row| {
            Rgba(bgra(width, height, y, cbcr, x as usize, row as usize))
        });
        Ok(Arc::new(RenderImage::new([Frame::new(image)])))
    }

    fn bgra(width: usize, height: usize, y: &[u8], cbcr: &[u8], x: usize, row: usize) -> [u8; 4] {
        let neighbor = |n: usize, limit: usize| {
            if n.is_multiple_of(2) {
                (n / 2).saturating_sub(1)
            } else {
                (n / 2 + 1).min(limit / 2 - 1)
            }
        };
        let (x0, x1) = (x / 2, neighbor(x, width));
        let (y0, y1) = (row / 2, neighbor(row, height));
        let chroma = |channel: usize| {
            let sample = |x: usize, y: usize| f32::from(cbcr[y * width + x * 2 + channel]);
            (9.0 * sample(x0, y0) + 3.0 * sample(x1, y0) + 3.0 * sample(x0, y1) + sample(x1, y1))
                / 16.0
                - 127.5
        };
        let luma = f32::from(y[row * width + x]);
        let (cb, cr) = (chroma(0), chroma(1));
        // RenderImage stores BGRA. Float-to-u8 casts saturate at the channel boundaries.
        [
            (luma + 1.772 * cb).round() as u8,
            (luma - 0.3441 * cb - 0.7141 * cr).round() as u8,
            (luma + 1.402 * cr).round() as u8,
            255,
        ]
    }
}
