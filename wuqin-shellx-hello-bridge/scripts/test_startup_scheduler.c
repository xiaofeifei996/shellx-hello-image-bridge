// Executes the exact production scheduler; no Foundation or copied algorithm.
#include "../Sources/WuqinShellXHelloBridgeStartup.h"
#include <assert.h>
#include <stdio.h>

static unsigned WuqinStartupChecks;
#define Check(x) do { assert(x); WuqinStartupChecks++; } while (0)

int main(void) {
    const double deadlines[] = {0, 2, 5, 12, 30};
    double delay = -1;
    WuqinShellXHelloBridgeStartupState state = {
        .required = WuqinShellXHelloBridgeStartupSpringBoard, .startedAt = 100
    };
    Check(wuqin_shellxhellobridge_startupNext(&state, 100, &delay) && delay == 0);
    state.completed = state.required;
    Check(!wuqin_shellxhellobridge_startupNext(&state, 100, &delay));
    Check(state.nextAttempt == 1);
    // Every possible subset of required stages must remain pending until all
    // are complete. Covers individual plugins and both host-specific masks.
    for (unsigned mask = 0; mask < (1u << 9); mask++) {
        for (unsigned host = 0; host < 2; host++) {
            unsigned required = host ? WuqinShellXHelloBridgeStartupPreferences
                                     : WuqinShellXHelloBridgeStartupSpringBoard;
            state = (WuqinShellXHelloBridgeStartupState){.required = required, .completed = mask};
            Check(wuqin_shellxhellobridge_startupNext(&state, 0, &delay) ==
                  ((mask & required) != required));
        }
    }
    state = (WuqinShellXHelloBridgeStartupState){.required = 1, .startedAt = 100};
    for (unsigned i = 0; i < 5; i++) {
        double now = i ? 100 + deadlines[i - 1] : 100;
        Check(wuqin_shellxhellobridge_startupNext(&state, now, &delay));
        Check(delay == 100 + deadlines[i] - now);
    }
    Check(!wuqin_shellxhellobridge_startupNext(&state, 1000, &delay));
    Check(state.nextAttempt == 5);
    state = (WuqinShellXHelloBridgeStartupState){.required = 1, .startedAt = 100};
    Check(wuqin_shellxhellobridge_startupNext(&state, 104, &delay) && delay == 0);
    Check(wuqin_shellxhellobridge_startupNext(&state, 104, &delay) && delay == 0);
    Check(wuqin_shellxhellobridge_startupNext(&state, 104, &delay) && delay == 1);
    // Paused/busy main queue never turns deadlines into 0+2+5+12+30.
    Check(wuqin_shellxhellobridge_startupNext(&state, 140, &delay) && delay == 0);
    Check(wuqin_shellxhellobridge_startupNext(&state, 140, &delay) && delay == 0);
    Check(!wuqin_shellxhellobridge_startupNext(&state, 140, &delay));
    state = (WuqinShellXHelloBridgeStartupState){.required = 1};
    Check(!wuqin_shellxhellobridge_startupNext(&state, 0, NULL) && state.nextAttempt == 0);
    state.required = 0;
    Check(!wuqin_shellxhellobridge_startupNext(&state, 0, &delay));
    printf("PASS production startup scheduler: %u C assertions (not Objective-C/iOS/UI)\n", WuqinStartupChecks);
    return 0;
}
