#ifndef LECM_RUNTIME_H
#define LECM_RUNTIME_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

uint32_t lecm_runtime_abi_version(void);
uint8_t lecm_runtime_accepts_abi(uint32_t host_version);

#ifdef __cplusplus
}
#endif
#endif
