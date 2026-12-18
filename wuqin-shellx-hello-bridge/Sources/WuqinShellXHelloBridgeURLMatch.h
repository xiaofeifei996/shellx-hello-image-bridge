#ifndef WUQIN_SHELLX_HELLO_BRIDGE_URL_MATCH_H
#define WUQIN_SHELLX_HELLO_BRIDGE_URL_MATCH_H

#include <stdbool.h>
#include <stddef.h>
#include <string.h>

/* Deliberately narrow: no prefix/substring match, decoding, paths or extras.
 * NSURL schemes are case-insensitive; this plugin's root name is exact.
 * Both prefs://root=... and prefs:root=... are accepted. Other roots pass on.
 */
static inline bool wuqin_shellxhellobridge_matchesURLString(const char *value,
                                                              size_t length) {
    static const char scheme[] = "prefs:";
    static const char target[] = "root=shellx_hello";
    if (!value || length < sizeof(scheme) - 1) return false;
    for (size_t i = 0; i < sizeof(scheme) - 1; i++) {
        unsigned char c = (unsigned char)value[i];
        if (c >= 'A' && c <= 'Z') c = (unsigned char)(c + ('a' - 'A'));
        if (c != (unsigned char)scheme[i]) return false;
    }
    size_t offset = sizeof(scheme) - 1;
    if (length - offset >= 2 && value[offset] == '/' && value[offset + 1] == '/')
        offset += 2;
    return length - offset == sizeof(target) - 1 &&
           memcmp(value + offset, target, sizeof(target) - 1) == 0;
}

#endif
