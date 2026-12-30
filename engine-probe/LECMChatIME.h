#ifndef LECM_CHAT_IME_H
#define LECM_CHAT_IME_H

#include <stddef.h>
#include <stdint.h>

/* UIKit main thread only. Text is borrowed UTF-8; positions are Unicode
   scalar offsets. 0 = committed buffer, 1 = submit, 2 = keyboard dismissed. */
void lecm_horizon_chat_event(uint64_t session, uint32_t kind, const uint8_t *text,
                             size_t length, size_t cursor, size_t anchor);

#endif
