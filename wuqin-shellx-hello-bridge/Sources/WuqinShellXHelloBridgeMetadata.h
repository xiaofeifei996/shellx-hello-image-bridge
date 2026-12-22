#ifndef WUQIN_SHELLXHELLOBRIDGE_METADATA_H
#define WUQIN_SHELLXHELLOBRIDGE_METADATA_H

// Wakeups only: no URL, image, preference key or arbitrary payload is accepted.
// Completion means the native sync attempt returned, not that the file write succeeded.
#define WUQIN_SHELLX_METADATA_REQUEST "com.wuqin.shellxhellobridge.metadata.request"
#define WUQIN_SHELLX_METADATA_COMPLETED "com.wuqin.shellxhellobridge.metadata.completed"

#import <Foundation/Foundation.h>

// Both processes use exactly the same four identifiers and title policy.
static inline BOOL WuqinHelloActionIdentifier(id value) {
    return [value isKindOfClass:NSString.class] &&
        ([value isEqualToString:@"cn.zqbb.snapper3.plugin.ai.action.1"] ||
         [value isEqualToString:@"cn.zqbb.snapper3.plugin.ai.action.2"] ||
         [value isEqualToString:@"cn.zqbb.snapper3.plugin.ai.action.3"] ||
         [value isEqualToString:@"cn.zqbb.snapper3.plugin.ai.action.4"]);
}

static inline NSString *WuqinHelloRowIdentifier(id rowID) {
    if (![rowID isKindOfClass:NSString.class] || ![rowID hasPrefix:@"plugin_"]) return nil;
    NSString *identifier = [rowID substringFromIndex:@"plugin_".length];
    return WuqinHelloActionIdentifier(identifier) ? identifier : nil;
}

// Bounded read-only snapshot, also used by SpringBoard after native sync.
BOOL wuqin_shellxsettingsnames_read(NSDictionary<NSString *, NSString *> **output);

// The four Hello actions are tracked one by one. A SHELLX alias wins by default,
// until Hello changes that action's own name; then only that action shows the
// newer Hello name. Both processes share this decision; SHELLX and Hello
// preferences are only read, never written. The adapter's own small state file
// remembers only the last Hello names and each page's last alias/winner.
// NO means the native configuration could not be read; YES with an empty
// dictionary means aliases are validly empty and may update resolver state.
BOOL wuqin_shellxsettingsnames_aliases(NSString *scope,
                                       NSDictionary<NSString *, NSString *> **output);
// One scope shared by the Preferences action-menu page and SpringBoard's
// action menu: both surfaces observe the same per-action Hello/alias state,
// so editing an alias in either place cannot leave the two showing different
// names. Legacy per-page records are read once when this scope is still empty.
NSString *wuqin_shellxsettingsnames_sharedScope(void);
NSDictionary<NSString *, NSString *> *wuqin_shellxsettingsnames_resolve(
    NSDictionary<NSString *, NSString *> *hello,
    NSDictionary<NSString *, NSString *> *aliases,
    NSString *scope,
    BOOL aliasesAvailable);

#endif
