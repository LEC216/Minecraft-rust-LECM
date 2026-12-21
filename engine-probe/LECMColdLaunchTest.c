#define _POSIX_C_SOURCE 200809L
#if defined(__APPLE__)
#define _DARWIN_C_SOURCE 1
#endif
#include "LECMColdLaunch.h"
#include <assert.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

struct calls { int ready; int engine; int launcher; int allowed; };
static const char marker[] = ".engine-start-once.v1";

static int ready(void *ctx) {
    struct calls *c = ctx;
    c->ready++;
    return c->allowed;
}

static int engine(void *ctx) {
    ((struct calls *)ctx)->engine++;
    return 12; /* Even on engine failure the launcher must not start here. */
}

static int launcher(void *ctx) {
    ((struct calls *)ctx)->launcher++;
    return 8;
}

int main(int argc, char **argv) {
    assert(argc == 2);
    const int dir = open(argv[1], O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    assert(dir >= 0);
    struct calls count = {.allowed = 1};
    assert(lecm_start_one_app(dir, &count, ready, engine, launcher) == 8);
    assert(count.launcher == 1 && count.engine == 0 && count.ready == 0);
    assert(lecm_request_engine(dir) == 0);
    assert(lecm_request_engine(dir) == 0);
    assert(lecm_start_one_app(dir, &count, ready, engine, launcher) == 12);
    assert(count.launcher == 1 && count.engine == 1 && count.ready == 1);
    assert(lecm_take_engine_request(dir) == LECM_ENGINE_REQUEST_NONE);
    assert(lecm_start_one_app(dir, &count, ready, engine, launcher) == 8);
    assert(count.launcher == 2 && count.engine == 1 && count.ready == 1);

    assert(lecm_request_engine(dir) == 0);
    count.allowed = 0;
    assert(lecm_start_one_app(dir, &count, ready, engine, launcher) == 8);
    assert(count.launcher == 3 && count.engine == 1 && count.ready == 2);
    assert(lecm_take_engine_request(dir) == LECM_ENGINE_REQUEST_NONE);

    const int data = openat(dir, "save-test", O_CREAT | O_WRONLY | O_EXCL, 0600);
    assert(data >= 0);
    assert(write(data, "keep", 4) == 4);
    assert(close(data) == 0);
    assert(symlinkat("save-test", dir, marker) == 0);
    assert(lecm_request_engine(dir) == -1);
    assert(lecm_take_engine_request(dir) == LECM_ENGINE_REQUEST_ERROR);
    assert(lecm_start_one_app(dir, &count, ready, engine, launcher) == 8);
    assert(count.launcher == 4 && count.engine == 1 && count.ready == 2);
    struct stat st;
    assert(fstatat(dir, marker, &st, AT_SYMLINK_NOFOLLOW) == 0 && S_ISLNK(st.st_mode));
    assert(fstatat(dir, "save-test", &st, AT_SYMLINK_NOFOLLOW) == 0 && st.st_size == 4);
    assert(unlinkat(dir, marker, 0) == 0);

    /* Invalid directory descriptors never fall through to the working dir. */
    assert(lecm_request_engine(AT_FDCWD) == -1);
    assert(lecm_take_engine_request(AT_FDCWD) == LECM_ENGINE_REQUEST_ERROR);

    assert(lecm_request_engine(dir) == 0);
    const pid_t child = fork();
    assert(child >= 0);
    if (child == 0) {
        const enum LECMEngineRequest status = lecm_take_engine_request(dir);
        _exit(status < 0 ? 2 : (int)status);
    }
    const enum LECMEngineRequest here = lecm_take_engine_request(dir);
    int result = 0;
    assert(waitpid(child, &result, 0) == child && WIFEXITED(result));
    assert(here >= 0 && WEXITSTATUS(result) <= 1);
    assert((int)here + WEXITSTATUS(result) == 1);
    assert(lecm_take_engine_request(dir) == LECM_ENGINE_REQUEST_NONE);
    assert(close(dir) == 0);
    return 0;
}
