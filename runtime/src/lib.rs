//! C ABI version handshake shared by the standalone probe and the combined iOS build.
#![deny(unsafe_op_in_unsafe_fn)]

/// Runtime bridge protocol version. Never panics or allocates.
// SAFETY: This is a unique LECM C ABI symbol, with one definition per executable.
#[unsafe(no_mangle)]
pub extern "C" fn lecm_runtime_abi_version() -> u32 {
    1
}

/// Returns 1 only when a host accepts the current protocol.
// SAFETY: This is a unique LECM C ABI symbol, with one definition per executable.
#[unsafe(no_mangle)]
pub extern "C" fn lecm_runtime_accepts_abi(host_version: u32) -> u8 {
    u8::from(host_version == lecm_runtime_abi_version())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn explicitly_rejects_unknown_abi() {
        assert_eq!(lecm_runtime_abi_version(), 1);
        assert_eq!(lecm_runtime_accepts_abi(1), 1);
        for invalid in [0, 2, u32::MAX] {
            assert_eq!(lecm_runtime_accepts_abi(invalid), 0);
        }
    }
}
