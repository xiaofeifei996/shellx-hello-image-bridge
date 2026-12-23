#ifndef WUQIN_SHELLXHELLOBRIDGE_STARTUP_H
#define WUQIN_SHELLXHELLOBRIDGE_STARTUP_H

#include <stddef.h>

// Process-local startup bookkeeping; no timers, IO or authorization decisions.
enum {
    WuqinShellXHelloBridgeStartupImage1 = 1u << 0,
    WuqinShellXHelloBridgeStartupImage2 = 1u << 1,
    WuqinShellXHelloBridgeStartupImage3 = 1u << 2,
    WuqinShellXHelloBridgeStartupImage4 = 1u << 3,
    WuqinShellXHelloBridgeStartupLauncher = 1u << 4,
    WuqinShellXHelloBridgeStartupMenu = 1u << 5,
    WuqinShellXHelloBridgeStartupURL = 1u << 6,
    WuqinShellXHelloBridgeStartupCommand = 1u << 7,
    WuqinShellXHelloBridgeStartupNames = 1u << 8,
    WuqinShellXHelloBridgeStartupSpringBoard = (1u << 7) - 1,
    WuqinShellXHelloBridgeStartupPreferences = (1u << 7) | (1u << 8)
};

typedef struct {
    unsigned required, completed;
    size_t nextAttempt;
    double startedAt;
} WuqinShellXHelloBridgeStartupState;

static inline int wuqin_shellxhellobridge_startupReady(
    const WuqinShellXHelloBridgeStartupState *state, unsigned stage) {
    return (state->completed & stage) == stage;
}

// Called only after the preceding attempt returned. At most one attempt is
// queued; preserve original absolute deadlines rather than adding 2+5+12+30.
static inline int wuqin_shellxhellobridge_startupNext(
    WuqinShellXHelloBridgeStartupState *state, double now, double *delay) {
    const double deadlines[] = {0, 2, 5, 12, 30};
    if (!delay || wuqin_shellxhellobridge_startupReady(state, state->required) ||
        state->nextAttempt >= sizeof(deadlines) / sizeof(deadlines[0])) return 0;
    double remaining = state->startedAt + deadlines[state->nextAttempt++] - now;
    *delay = remaining > 0.0 ? remaining : 0.0;
    return 1;
}

#endif
