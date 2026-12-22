use std::{
    ffi::{c_char, c_void, CStr},
    panic::{catch_unwind, AssertUnwindSafe},
    path::Path,
    ptr,
};

#[allow(dead_code)]
mod device_prepare;

type Reporter = extern "C" fn(u32, *mut c_void);

/// # Safety
/// The caller must follow the buffer, path and callback rules in DevicePrepareProbe.h.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lecm_prepare_probe_run(
    cache: *const c_char,
    destination: *const c_char,
    progress: Option<Reporter>,
    context: *mut c_void,
    error: *mut c_char,
    capacity: usize,
) -> i32 {
    if capacity > 0 && error.is_null() {
        return 2;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        if cache.is_null() || destination.is_null() {
            return Err((2, "cache and destination paths are required".to_owned()));
        }
        let cache = unsafe { CStr::from_ptr(cache) }.to_str();
        let destination = unsafe { CStr::from_ptr(destination) }.to_str();
        let (Ok(cache), Ok(destination)) = (cache, destination) else {
            return Err((2, "paths must be UTF-8".to_owned()));
        };
        if cache.is_empty() || destination.is_empty() {
            return Err((2, "paths may not be empty".to_owned()));
        }
        device_prepare::prepare_reporting(Path::new(cache), Path::new(destination), |phase| {
            if let Some(report) = progress {
                report(phase, context);
            }
        })
        .map_err(|error| (1, error))
    }));
    let (status, message) = match &result {
        Ok(Ok(())) => (0, ""),
        Ok(Err((status, message))) => (*status, message.as_str()),
        Err(_) => (3, "resource preparation panicked"),
    };
    if capacity > 0 {
        let mut n = (capacity - 1).min(message.len());
        while !message.is_char_boundary(n) {
            n -= 1;
        }
        unsafe {
            ptr::copy_nonoverlapping(message.as_ptr(), error.cast(), n);
            *error.add(n) = 0;
        }
    }
    status
}

// Required by the pinned hzr-device on iOS. This isolated ABI reports only
// coarse transaction phases; it does not forward internal exporter progress.
#[cfg(target_os = "ios")]
#[unsafe(no_mangle)]
extern "C" fn NCLRAssemblyProgress(_: i32, _: i32) {}
