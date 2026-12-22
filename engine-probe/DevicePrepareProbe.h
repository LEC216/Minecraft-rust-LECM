#ifndef LECM_DEVICE_PREPARE_PROBE_H
#define LECM_DEVICE_PREPARE_PROBE_H
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Synchronous phase checkpoints: 0 = checking input, 1 = assembling,
 * 2 = published. Invoked on the calling thread, never retained. */
typedef void (*lecm_prepare_probe_progress)(uint32_t phase, void *context);
enum {
    LECM_PREPARE_PROBE_OK = 0,
    LECM_PREPARE_PROBE_ERROR = 1,
    LECM_PREPARE_PROBE_BAD_ARGUMENT = 2,
    LECM_PREPARE_PROBE_PANIC = 3
};

/* Inputs must be separate valid NUL-terminated UTF-8 paths to a verified cache
 * and a new destination. The caller must serialize writes to the destination.
 * Error buffer is caller-owned, non-overlapping, and optionally NULL if capacity
 * is zero; otherwise it must cover capacity writable bytes. If present it always
 * receives a NUL-terminated string. Callback and context are borrowed only for
 * the call; the callback must not unwind, modify input/buffer or reenter. */
int32_t lecm_prepare_probe_run(const char *cache, const char *destination,
                               lecm_prepare_probe_progress progress, void *context,
                               char *error, size_t capacity);

#ifdef __cplusplus
}
#endif
#endif
