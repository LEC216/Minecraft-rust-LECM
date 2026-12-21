#ifndef LECM_HORIZON_LINK_PROBE_H
#define LECM_HORIZON_LINK_PROBE_H
#include <stdint.h>
uint8_t lecm_horizon_reference_is_26_3(void);
float lecm_horizon_reference_elapsed_ticks(int64_t start_ms, int64_t end_ms);
#endif
