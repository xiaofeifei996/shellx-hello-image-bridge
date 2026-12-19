#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <substrate.h>
#include <limits.h>
#include <float.h>
#include <stdlib.h>
#include <string.h>
#include <notify.h>
#import <dispatch/dispatch.h>
#import "WuqinShellXHelloBridgeMetadata.h"

// SpringBoard owns the native snapshot: refresh before the screenshot-menu
// rebuild, or after our Preferences-only adapter requests a metadata refresh.
// Neither entry opens a screenshot nor changes menu selections or aliases.
static BOOL WuqinMenuRefreshHookInstalled;
static id WuqinMenuRefreshBundleObserver;
static void (*WuqinOriginalReloadPluginsUI)(id, SEL);
static BOOL WuqinMetadataRequestRegistered;
static BOOL WuqinMetadataRequestPending;
static int WuqinMetadataRequestToken;
static NSTimeInterval WuqinMetadataLastSync = -DBL_MAX;

static BOOL wuqin_menurefresh_isSpringBoard(void) {
    return [[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.springboard"];
}

static BOOL wuqin_menurefresh_methodType(Method method, unsigned int argument,
                                         const char *expected) {
    if (!method) return NO;
    char *actual = argument == UINT_MAX ? method_copyReturnType(method)
                                        : method_copyArgumentType(method, argument);
    BOOL matches = actual && strcmp(actual, expected) == 0;
    free(actual);
    return matches;
}

static BOOL wuqin_menurefresh_hasSignature(Method method, const char *returnType,
                                            unsigned int argumentCount) {
    return method && method_getNumberOfArguments(method) == argumentCount &&
        wuqin_menurefresh_methodType(method, UINT_MAX, returnType) &&
        wuqin_menurefresh_methodType(method, 0, "@") &&
        wuqin_menurefresh_methodType(method, 1, ":");
}

static void wuqin_menurefresh_syncPluginMetadata(void) {
    if (![NSThread isMainThread]) return;
    @try {
        Class managerClass = NSClassFromString(@"SHELLXPluginManager");
        SEL sharedSelector = @selector(sharedInstance);
        Method sharedMethod = managerClass ? class_getClassMethod(managerClass, sharedSelector) : NULL;
        if (!wuqin_menurefresh_hasSignature(sharedMethod, "@", 2)) return;

        id manager = ((id (*)(id, SEL))objc_msgSend)(managerClass, sharedSelector);
        SEL syncSelector = NSSelectorFromString(@"syncPluginsToSettings");
        Method syncMethod = manager ? class_getInstanceMethod([manager class], syncSelector) : NULL;
        if (!wuqin_menurefresh_hasSignature(syncMethod, "v", 2)) return;
        ((void (*)(id, SEL))objc_msgSend)(manager, syncSelector);
    } @catch (NSException *exception) {
        NSLog(@"[WuqinShellXHelloBridge] Plugin metadata refresh skipped (%@)", exception.name);
    }
}

static void wuqin_menurefresh_reloadPluginsUI(id self, SEL command) {
    // SHELLX's sync method writes the metadata snapshot consumed by the
    // original UI rebuild. Run it first, and always preserve the original path.
    wuqin_menurefresh_syncPluginMetadata();
    if (WuqinOriginalReloadPluginsUI)
        WuqinOriginalReloadPluginsUI(self, command);
}

static void wuqin_menurefresh_registerMetadataRequests(void) {
    if (WuqinMetadataRequestRegistered || !wuqin_menurefresh_isSpringBoard()) return;
    WuqinMetadataRequestRegistered =
        notify_register_dispatch(WUQIN_SHELLX_METADATA_REQUEST, &WuqinMetadataRequestToken,
                                 dispatch_get_main_queue(), ^(__unused int token) {
        if (WuqinMetadataRequestPending) return;
        WuqinMetadataRequestPending = YES;
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        NSTimeInterval delay = MAX(0.0, WuqinMetadataLastSync + 1.0 - now);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            WuqinMetadataRequestPending = NO;
            // The request is a bounded wakeup only. Keep the existing class and ABI guards.
            wuqin_menurefresh_syncPluginMetadata();
            WuqinMetadataLastSync = NSProcessInfo.processInfo.systemUptime;
            (void)notify_post(WUQIN_SHELLX_METADATA_COMPLETED);
        });
    }) == NOTIFY_STATUS_OK;
}

static BOOL wuqin_menurefresh_tryInstall(void) {
    if (!wuqin_menurefresh_isSpringBoard()) return NO;
    wuqin_menurefresh_registerMetadataRequests();
    if (WuqinMenuRefreshHookInstalled) return YES;
    Class cls = NSClassFromString(@"SSAreaCaptureWindow");
    SEL selector = NSSelectorFromString(@"reloadPluginsUI");
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!wuqin_menurefresh_hasSignature(method, "v", 2)) return NO;
    MSHookMessageEx(cls, selector, (IMP)wuqin_menurefresh_reloadPluginsUI,
                    (IMP *)&WuqinOriginalReloadPluginsUI);
    WuqinMenuRefreshHookInstalled = WuqinOriginalReloadPluginsUI != NULL;
    return WuqinMenuRefreshHookInstalled;
}

void wuqin_shellxhellobridge_installPluginNameRefresh(void) {
    if (![NSThread isMainThread] || !wuqin_menurefresh_isSpringBoard()) return;
    wuqin_menurefresh_registerMetadataRequests();
    if (wuqin_menurefresh_tryInstall()) return;
    if (!WuqinMenuRefreshBundleObserver) {
        WuqinMenuRefreshBundleObserver =
            [[NSNotificationCenter defaultCenter]
                addObserverForName:NSBundleDidLoadNotification
                            object:nil
                             queue:[NSOperationQueue mainQueue]
                        usingBlock:^(__unused NSNotification *notification) {
            if (wuqin_menurefresh_tryInstall()) {
                [[NSNotificationCenter defaultCenter]
                    removeObserver:WuqinMenuRefreshBundleObserver];
                WuqinMenuRefreshBundleObserver = nil;
            }
        }];
    }
}
