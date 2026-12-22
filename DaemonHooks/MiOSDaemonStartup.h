#pragma once
#include "MiOSBootLog.h"
#include <stdatomic.h>
#include <stdint.h>

// The loader filter and the binary must agree.  No fallback to a generic
// "daemon" path, even when both names happen to be on the allowlist.
static inline bool MiOSDaemonProcessMatches(const char *expected, const char *actual, bool springboard) {
    return expected && actual && strcmp(MiOSBootModule(actual), "unknown") != 0 &&
           strcmp(expected, actual) == 0 && springboard == (strcmp(actual, "SpringBoard") == 0);
}

typedef enum {
    MiOSDaemonSkip,
    MiOSDaemonPassThrough,
    MiOSDaemonStartWithLeases
} MiOSDaemonStartupMode;

// Only the build can establish whether a lease writer exists. An empty
// preferences directory, an old report or a previous lease is not proof.
static inline MiOSDaemonStartupMode MiOSDaemonModeForProcess(const char *expected, const char *actual,
                                                             bool springboard, bool hasLeaseWriter) {
    if (!MiOSDaemonProcessMatches(expected, actual, springboard)) return MiOSDaemonSkip;
    return hasLeaseWriter ? MiOSDaemonStartWithLeases : MiOSDaemonPassThrough;
}

static inline bool MiOSDaemonMayInstall(bool granted, bool springboard, bool hasRequestContext) {
    return granted && (springboard || hasRequestContext);
}

// A late return from a synchronous grant request cannot authorize startup.
#define MIOS_PROFILE_WINDOW_NS UINT64_C(5000000000)
static inline bool MiOSDaemonGrantInTime(uint64_t start, uint64_t now) {
    return start && now >= start && now - start < MIOS_PROFILE_WINDOW_NS;
}

// dyld may announce many images on different threads. Never wait for the
// installer under the loader lock. Keep at most one wakeup queued. Clear
// pending before processing, so an arrival during a pass schedules another.
// Stop listening after two passes or the timed retry.
enum { MiOSDaemonMaxImageRetries = 2 };
typedef struct {
    atomic_bool listening;
    atomic_bool pending;
    unsigned completed;  // installation queue only
} MiOSDaemonRetryState;

static inline bool MiOSDaemonQueueImageRetry(MiOSDaemonRetryState *state) {
    return atomic_load(&state->listening) && !atomic_exchange(&state->pending, true);
}
static inline bool MiOSDaemonBeginImageRetry(MiOSDaemonRetryState *state) {
    if (!atomic_load(&state->listening) || state->completed >= MiOSDaemonMaxImageRetries) return false;
    if (++state->completed == MiOSDaemonMaxImageRetries) atomic_store(&state->listening, false);
    atomic_store(&state->pending, false);
    return true;
}
