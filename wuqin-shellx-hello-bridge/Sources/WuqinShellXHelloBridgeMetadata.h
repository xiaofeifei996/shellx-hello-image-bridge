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

// The four Hello actions are tracked one by one across both SHELLX menu
// configurations. The most recently edited menu's alias wins (action menu as
// the stable tie-break when both changed at once) and is shown in both the
// initial bottom bar and the selected-area action menu. Clearing or resetting
// an alias falls back to Hello's current name. Both processes share this
// decision; SHELLX and Hello preferences are only read, never written.
// NO means the plist or menu value could not be read; YES with an empty
// dictionary means the menu is validly empty (including a missing key after
// SHELLX's restore-defaults), which must clear old aliases.
BOOL wuqin_shellxsettingsnames_aliases(NSString *scope,
                                       NSDictionary<NSString *, NSString *> **output);
// One scope shared by the Preferences menu pages and SpringBoard's two bars:
// every surface observes the same per-action Hello/initial/action state, so
// editing or restoring an alias in either menu updates both displays. Legacy
// per-page records are read once when this scope is still empty.
NSString *wuqin_shellxsettingsnames_sharedScope(void);
NSDictionary<NSString *, NSString *> *wuqin_shellxsettingsnames_resolve(
    NSDictionary<NSString *, NSString *> *hello,
    NSDictionary<NSString *, NSString *> *initialAliases,
    BOOL initialAvailable,
    NSDictionary<NSString *, NSString *> *actionAliases,
    BOOL actionAvailable,
    NSString *scope);

#endif
