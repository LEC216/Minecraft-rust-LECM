#ifndef LECM_HORIZON_ENTRY_H
#define LECM_HORIZON_ENTRY_H

#include <stddef.h>
#include <stdint.h>

/* Invoke only from the initial iOS main thread before UIKit starts.
   No other application entry may run afterwards, even on error. */
int32_t lecm_horizon_enter_ios(void);

/* Opt-in direct host: called once, before UIKit starts. A later SwiftUI
   button posts an event; it does not synchronously initialize the engine. */
int32_t lecm_horizon_enter_host_ios(void);
/* A null name with length zero keeps Horizon's normal offline fallback. */
int32_t lecm_horizon_request_start(const char *name, size_t length);

/* Join on the existing game host; authentication remains Horizon's. */
int32_t lecm_horizon_request_join(const char *name, size_t name_length,
                                  const char *address, size_t address_length);
/* Status-only query. Call on a worker. Returns a bounded JSON summary length. */
size_t lecm_horizon_server_status(const char *address, size_t length,
                                  uint8_t *output, size_t capacity);

#endif
