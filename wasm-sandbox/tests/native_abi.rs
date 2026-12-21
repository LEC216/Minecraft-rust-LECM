// Exercise the exact C entry point used by Swift, on the host.
#[path = "../../engine-probe/LECMWasmABI.rs"]
mod abi;

use abi::lecm_wasm_run_i32;

const ADD_ONE: &[u8] = &[
    0x00, 0x61, 0x73, 0x6d, 1, 0, 0, 0,
    1, 6, 1, 0x60, 1, 0x7f, 1, 0x7f,
    3, 2, 1, 0,
    7, 12, 1, 8, 0x6c, 0x65, 0x63, 0x6d, 0x5f, 0x72, 0x75, 0x6e, 0, 0,
    10, 9, 1, 7, 0, 0x20, 0, 0x41, 1, 0x6a, 0x0b,
];

#[test]
fn swift_abi_returns_the_guest_result() {
    let mut output = -1;
    // These are valid disjoint buffers for the duration of the call.
    let status = unsafe { lecm_wasm_run_i32(ADD_ONE.as_ptr(), ADD_ONE.len(), 41, &mut output) };
    assert_eq!((status, output), (0, 42));
}

#[test]
fn malformed_bytes_leave_output_unchanged() {
    let mut output = 123;
    let invalid = b"not Wasm";
    let status = unsafe { lecm_wasm_run_i32(invalid.as_ptr(), invalid.len(), 41, &mut output) };
    assert_eq!((status, output), (3, 123));
}
