#include "DevicePrepareProbe.h"
#include <assert.h>
#include <string.h>

struct recorder { uint32_t phases[3]; unsigned count; };

static void record(uint32_t phase, void *context) {
    struct recorder *r = context;
    assert(r->count < 3);
    r->phases[r->count++] = phase;
}

int main(int argc, char **argv) {
    assert(argc == 3);
    struct recorder progress = {0};
    char short_error[2] = {'x', 'x'};
    char error[256] = "";
    assert(lecm_prepare_probe_run(NULL, NULL, record, &progress, short_error, sizeof short_error)
           == LECM_PREPARE_PROBE_BAD_ARGUMENT);
    assert(progress.count == 0 && short_error[0] != 0 && short_error[1] == 0);
    assert(lecm_prepare_probe_run(NULL, NULL, NULL, NULL, NULL, 0)
           == LECM_PREPARE_PROBE_BAD_ARGUMENT);

    assert(lecm_prepare_probe_run(argv[1], argv[2], record, &progress, error, sizeof error)
           == LECM_PREPARE_PROBE_ERROR);
    assert(progress.count == 2 && progress.phases[0] == 0 && progress.phases[1] == 1);
    assert(strstr(error, "Horizon assembly: ") == error);
    return 0;
}
