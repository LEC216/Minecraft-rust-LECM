//! Check a selected package with Horizon itself before installing it.
use std::{
    ffi::{CStr, c_char},
    panic::catch_unwind,
    path::Path,
    ptr,
};

use horizon_client::content_files::{Kind, validate};
use horizon_mods::{Content, Package, lecm_check_component};

fn check(path: &Path, name: &str) -> Result<(i32, String), ()> {
    if !std::fs::symlink_metadata(path).map_err(|_| ())?.is_file() {
        return Err(());
    }
    validate(path, Kind::Mods, name, || false).map_err(|_| ())?;
    let package = Package::read(path).map_err(|_| ())?;
    Content::read(path, &package.manifest).map_err(|_| ())?;
    let status = if package.wasm.is_some() {
        lecm_check_component(&package).map_err(|_| ())?;
        1
    } else {
        0
    };
    Ok((status, package.manifest.id))
}

/// # Safety
/// The pointers must obey the buffer and staged-file contract in LECMHmod.h.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lecm_hmod_check(
    staged_path: *const c_char,
    name: *const c_char,
    out_id: *mut c_char,
    out_id_capacity: usize,
) -> i32 {
    if staged_path.is_null() || name.is_null() || out_id.is_null() || out_id_capacity < 65 {
        return 2;
    }
    let result = catch_unwind(|| {
        // SAFETY: The C caller owns these stable NUL-terminated inputs.
        let path = unsafe { CStr::from_ptr(staged_path) }.to_str().map_err(|_| ())?;
        let name = unsafe { CStr::from_ptr(name) }.to_str().map_err(|_| ())?;
        check(Path::new(path), name)
    });
    let Ok(Ok((status, id))) = result else { return 2 };
    if !(1..=64).contains(&id.len())
        || !id.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
    {
        return 2;
    }
    // SAFETY: A successful validation supplies at most 64 bytes; caller owns
    // a separate 65-byte-or-larger output buffer.
    unsafe {
        ptr::copy_nonoverlapping(id.as_ptr(), out_id.cast(), id.len());
        out_id.add(id.len()).write(0);
    }
    status
}


/// # Safety
/// For a non-null buffer the caller supplies capacity writable bytes.
#[cfg(target_os = "ios")]
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lecm_hmod_directory(out: *mut c_char, capacity: usize) -> i32 {
    use std::os::unix::ffi::OsStrExt;
    let Ok(root) = horizon_client::ios_paths::app_support() else { return 0 };
    let dir = horizon_client::ios_paths::mods_dir(&root);
    let bytes = dir.as_os_str().as_bytes();
    if out.is_null() || capacity <= bytes.len() || bytes.contains(&0) { return 0 }
    unsafe {
        ptr::copy_nonoverlapping(bytes.as_ptr(), out.cast(), bytes.len());
        out.add(bytes.len()).write(0);
    }
    1
}

/// # Safety
/// id points to a stable NUL-terminated UTF-8 string for this call.
#[cfg(target_os = "ios")]
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lecm_hmod_discoverable(id: *const c_char) -> i32 {
    if id.is_null() { return 0 }
    let Ok(id) = (unsafe { CStr::from_ptr(id) }).to_str() else { return 0 };
    if !(1..=64).contains(&id.len())
        || !id.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
    { return 0 }
    let Ok(root) = horizon_client::ios_paths::app_support() else { return 0 };
    let dir = horizon_client::ios_paths::mods_dir(&root);
    let expected = dir.join(format!("{id}.hmod"));
    i32::from(horizon_mods::find(&dir).contains(&expected)
        && Package::read(&expected).is_ok_and(|p| p.manifest.id == id))
}
