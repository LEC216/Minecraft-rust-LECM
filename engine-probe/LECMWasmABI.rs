//! C ABI for the sandbox within the combined iOS archive.
use lecm_wasm_sandbox::{MAX_MODULE_BYTES, SandboxError, run_i32};
use std::{panic::catch_unwind, slice};

/// # Safety
/// The caller must uphold the buffer and thread rules of LECMWasm.h.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lecm_wasm_run_i32(
    bytes: *const u8,
    byte_count: usize,
    input: i32,
    output: *mut i32,
) -> i32 {
    if byte_count > MAX_MODULE_BYTES {
        return 2;
    }
    if output.is_null() || !output.is_aligned() || (bytes.is_null() && byte_count != 0) {
        return 1;
    }

    let result = catch_unwind(|| {
        let input_bytes = if byte_count == 0 {
            &[]
        } else {
            // SAFETY: Length is bounded; the caller owns the readable buffer.
            unsafe { slice::from_raw_parts(bytes, byte_count) }
        };
        run_i32(input_bytes, input)
    });
    match result {
        Ok(Ok(value)) => {
            // SAFETY: Caller guarantees a writable, aligned, disjoint i32.
            unsafe { output.write(value) };
            0
        }
        Ok(Err(error)) => match error {
            SandboxError::ModuleTooLarge => 2,
            SandboxError::InvalidModule => 3,
            SandboxError::ImportsDenied => 4,
            SandboxError::InstantiationRejected => 5,
            SandboxError::InvalidEntryPoint => 6,
            SandboxError::FuelExhausted => 7,
            SandboxError::GuestTrapped => 8,
            SandboxError::RuntimeConfiguration => 9,
        },
        Err(_) => 9,
    }
}
