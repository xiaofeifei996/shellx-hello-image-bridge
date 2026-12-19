#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <substrate.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>

// SHELLX 11.3 caches plugin metadata for its UI. Rebuild that snapshot just
// before the area window reconstructs its plugin menu, so Hello's current
// action names are visible when the user returns to SHELLX.
static BOOL WuqinMenuRefreshHookInstalled;
static id WuqinMenuRefreshBundleObserver;
static void (*WuqinOriginalReloadPluginsUI)(id, SEL);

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
        if (!wuqin_menurefresh_hasSignature(sharedMethod, "@", 2) ||
            !wuqin_menurefresh_methodType(sharedMethod, 0, "#")) return;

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

static BOOL wuqin_menurefresh_tryInstall(void) {
    if (WuqinMenuRefreshHookInstalled || !wuqin_menurefresh_isSpringBoard())
        return WuqinMenuRefreshHookInstalled;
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
    if (!wuqin_menurefresh_isSpringBoard() || WuqinMenuRefreshHookInstalled) return;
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
