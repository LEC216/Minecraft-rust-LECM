#ifndef LECM_WASM_H
#define LECM_WASM_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define LECM_WASM_MAX_MODULE_BYTES 262144

// One synchronous call on a worker, not the UIKit/render thread.
// bytes must remain readable and output writable until the call returns.
// For byte_count == 0, bytes may be NULL. The buffers must not overlap.
// On error output is unchanged. The guest cannot access host pointers.
// 0 success; 1 invalid pointer; 2 oversized; 3 invalid module; 4 imports denied;
// 5 initialization rejected; 6 wrong entry point; 7 fuel exhausted;
// 8 guest trapped; 9 Wasm runtime failed.
int32_t lecm_wasm_run_i32(
    const uint8_t *bytes, size_t byte_count, int32_t input, int32_t *output
);

#ifdef __cplusplus
}
#endif

#endif
