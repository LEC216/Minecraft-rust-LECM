#include "../engine-probe/LECMColdLaunch.h"
#include "../engine-probe/LECMHorizonEntry.h"
#include <unistd.h>

extern int lecm_swift_activate_audio_session(void);

#if defined(LECM_ENGINE_DIRECT_START)
int main(void) {
    (void)lecm_swift_activate_audio_session();
    return lecm_horizon_enter_host_ios();
}
#else
extern int lecm_swift_open_launch_directory(void);
extern int lecm_swift_engine_ready(void);
extern void lecm_swift_enter_launcher(void);

static int ready(void *context) {
    (void)context;
    return lecm_swift_engine_ready();
}

static int start_engine(void *context) {
    (void)context;
    (void)lecm_swift_activate_audio_session();
    return lecm_horizon_enter_ios();
}

static int start_launcher(void *context) {
    (void)context;
    lecm_swift_enter_launcher();
    return 0;
}

int main(void) {
    const int dir = lecm_swift_open_launch_directory();
    const int result = lecm_start_one_app(dir, 0, ready, start_engine, start_launcher);
    if (dir >= 0) {
        close(dir);
    }
    return result;
}
#endif
