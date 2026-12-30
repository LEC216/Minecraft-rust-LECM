#define _POSIX_C_SOURCE 200809L
#if defined(__APPLE__)
#define _DARWIN_C_SOURCE 1
#endif
#include "LECMHorizonEntry.h"
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <unistd.h>

int lecm_swift_open_launch_directory(void) {
    const char *path = getenv("LECM_TEST_LAUNCH_DIR");
    if (!path) { abort(); }
    return open(path, O_RDONLY | O_DIRECTORY);
}

int lecm_swift_engine_ready(void) {
    return getenv("LECM_TEST_ENGINE_READY") != NULL;
}

void lecm_swift_enter_launcher(void) {
    if (write(STDOUT_FILENO, "launcher\n", 9) != 9) { abort(); }
}

int lecm_swift_activate_audio_session(void) {
    return 0;
}

int32_t lecm_horizon_enter_ios(void) {
    if (write(STDOUT_FILENO, "engine\n", 7) != 7) { abort(); }
    return 42;
}
