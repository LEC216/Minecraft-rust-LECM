#define _POSIX_C_SOURCE 200809L
#if defined(__APPLE__)
#define _DARWIN_C_SOURCE 1
#endif
#include "LECMColdLaunch.h"
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

static const char marker[] = ".engine-start-once.v1";

static enum LECMEngineRequest inspect(int dir) {
    if (dir < 0) {
        errno = EBADF;
        return LECM_ENGINE_REQUEST_ERROR;
    }
    struct stat st;
    if (fstatat(dir, marker, &st, AT_SYMLINK_NOFOLLOW) == -1) {
        return errno == ENOENT ? LECM_ENGINE_REQUEST_NONE : LECM_ENGINE_REQUEST_ERROR;
    }
    if (!S_ISREG(st.st_mode) || st.st_size != 0 || st.st_nlink != 1 ||
        st.st_uid != geteuid() || (st.st_mode & 0077) != 0) {
        errno = EINVAL;
        return LECM_ENGINE_REQUEST_ERROR;
    }
    return LECM_ENGINE_REQUEST_PENDING;
}

int lecm_request_engine(int app_dir) {
    if (app_dir < 0) {
        errno = EBADF;
        return -1;
    }
    const int fd = openat(app_dir, marker,
                          O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd >= 0) {
        return close(fd);
    }
    if (errno == EEXIST) {
        if (inspect(app_dir) == LECM_ENGINE_REQUEST_PENDING) {
            return 0;
        }
    }
    return -1;
}

enum LECMEngineRequest lecm_take_engine_request(int app_dir) {
    const enum LECMEngineRequest state = inspect(app_dir);
    if (state != LECM_ENGINE_REQUEST_PENDING) {
        return state;
    }
    if (unlinkat(app_dir, marker, 0) == 0) {
        return LECM_ENGINE_REQUEST_PENDING;
    }
    return errno == ENOENT ? LECM_ENGINE_REQUEST_NONE : LECM_ENGINE_REQUEST_ERROR;
}

int lecm_start_one_app(int app_dir, void *context, LECMEngineReady engine_ready,
                       LECMAppStart engine, LECMAppStart launcher) {
    if (!engine_ready || !engine || !launcher) {
        errno = EINVAL;
        return -1;
    }
    if (lecm_take_engine_request(app_dir) == LECM_ENGINE_REQUEST_PENDING &&
        engine_ready(context) == 1) {
        return engine(context);
    }
    return launcher(context);
}
