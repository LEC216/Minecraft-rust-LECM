#ifndef LECM_COLD_LAUNCH_H
#define LECM_COLD_LAUNCH_H

/* app_dir is an open descriptor for the private Application Support/LECM
   directory, not the prepared resources or the writable saves directory. */
enum LECMEngineRequest {
    LECM_ENGINE_REQUEST_ERROR = -1,
    LECM_ENGINE_REQUEST_NONE = 0,
    LECM_ENGINE_REQUEST_PENDING = 1,
};

/* Upsert an empty, one-use private marker. Does not overwrite an existing file.
   Returns 0 on success, -1 on error (errno is preserved). */
int lecm_request_engine(int app_dir);

/* Atomically removes a valid marker before returning PENDING. */
enum LECMEngineRequest lecm_take_engine_request(int app_dir);

typedef int (*LECMAppStart)(void *context);
typedef int (*LECMEngineReady)(void *context);

/* Call from the process's initial main thread BEFORE any UIKit startup.
   engine_ready must not start UIKit. A selection invokes exactly one owner.
   If the engine entry returns, propagate its status; never start the launcher
   in the same process afterwards. Invalid arguments return -1. */
int lecm_start_one_app(int app_dir, void *context, LECMEngineReady engine_ready,
                       LECMAppStart engine, LECMAppStart launcher);

#endif
