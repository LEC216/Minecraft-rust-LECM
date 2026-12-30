#ifndef LECM_HMOD_H
#define LECM_HMOD_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Check a private, stable, staged .hmod file off the UI thread.
// Strings are UTF-8 and NUL terminated. Supply a disjoint 65-byte ID buffer.
// 0 = content only, 1 = compatible Wasm component, 2 = rejected.
// Successful checks write the canonical NUL-terminated manifest ID; the
// buffer is unchanged on error. No component code is executed by this call.
int32_t lecm_hmod_check(
    const char *staged_path, const char *name, char *out_id, size_t out_id_capacity
);

// Absolute runtime Mods directory and post-install discovery check.
int32_t lecm_hmod_directory(char *out, size_t capacity);
int32_t lecm_hmod_discoverable(const char *id);

#ifdef __cplusplus
}
#endif

#endif
