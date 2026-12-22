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
// Read one native menu configuration without changing it. The returned map is
// Hello action identifier -> non-empty SHELLX customName.
BOOL wuqin_shellxsettingsnames_readMenuAliases(NSString *menuKey,
                                                NSDictionary<NSString *, NSString *> **output);
// Merge the two read-only SHELLX menu alias maps into one display-only name
// map. The last changed menu wins per action; simultaneous changes prefer the
// action menu. Only this tweak's small arbitration state is persisted.
NSDictionary<NSString *, NSString *> *wuqin_shellxsettingsnames_resolveSharedAliases(
    NSDictionary<NSString *, NSString *> *initialAliases,
    NSDictionary<NSString *, NSString *> *actionAliases);

#endif
