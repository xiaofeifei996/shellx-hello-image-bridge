#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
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
// Display only: never rewrite aliases, enabled flags, icons or ordering.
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

// SHELLX 11.3 resolves each displayed plugin by id during the rebuild.
// Keep every successful lookup (even other plugins) in the native order.
static char WuqinMenuRefreshLookups;
static id (*WuqinOriginalPluginForId)(id, SEL, id);
static id wuqin_menurefresh_pluginForId(id self, SEL cmd, id rowID) {
    id plugin = WuqinOriginalPluginForId(self, cmd, rowID);
    if (plugin && [NSThread isMainThread]) {
        NSMutableArray *ids = objc_getAssociatedObject(self, &WuqinMenuRefreshLookups);
        if (ids) [ids addObject:WuqinHelloRowIdentifier(rowID) ?: @""];
    }
    return plugin;
}

static id wuqin_menurefresh_object(id object, NSString *getter) {
    SEL sel = NSSelectorFromString(getter);
    Method m = object ? class_getInstanceMethod(object_getClass(object), sel) : NULL;
    if (!wuqin_menurefresh_hasSignature(m, "@", 2)) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, sel);
}

static void wuqin_menurefresh_showTitles(id window, NSArray *ids) {
    if (!ids.count || ids.count > 512) return;
    NSMutableArray *labels = [NSMutableArray array];
    NSMutableArray *bars = [NSMutableArray array];
    NSMutableArray *controls = [NSMutableArray array];
    NSArray *barKeys = @[@"initialBottomBar", @"actionStack"];
    NSArray *actions = @[@"pluginInitBtnTapped:", @"pluginActionBtnTapped:"];
    for (NSUInteger i = 0; i < barKeys.count; i++) {
        id stack = wuqin_menurefresh_object(window, barKeys[i]);
        if (!stack) continue;
        NSArray *views = wuqin_menurefresh_object(stack, @"arrangedSubviews");
        if (![views isKindOfClass:NSArray.class]) return;
        for (UIControl *view in views) {
            if (![view isKindOfClass:UIControl.class]) continue;
            NSArray *targets = [view actionsForTarget:window forControlEvent:UIControlEventTouchUpInside];
            if (![targets containsObject:actions[i]]) continue;
            id label = wuqin_menurefresh_object(view, @"titleLabel");
            [labels addObject:[label isKindOfClass:UILabel.class] ? label : NSNull.null];
            [bars addObject:@(i)];
            [controls addObject:view];
        }
    }
    // Unknown layout: leave every native title and control alone rather than guessing.
    if (labels.count != ids.count || controls.count != ids.count || bars.count != ids.count) return;
    NSDictionary *names = nil;
    if (!wuqin_shellxsettingsnames_read(&names)) return;
    NSDictionary<NSString *, NSString *> *initialAliases = nil;
    NSDictionary<NSString *, NSString *> *actionAliases = nil;
    BOOL initialAvailable = wuqin_shellxsettingsnames_aliases(@"springboard-initial", &initialAliases);
    BOOL actionAvailable = wuqin_shellxsettingsnames_aliases(@"springboard-action", &actionAliases);
    NSDictionary *actionNames = wuqin_shellxsettingsnames_resolve(
        names, initialAliases, initialAvailable, actionAliases, actionAvailable,
        wuqin_shellxsettingsnames_sharedScope());
    for (NSUInteger i = 0; i < ids.count; i++) {
        NSString *candidate = ids[i];
        if (!WuqinHelloActionIdentifier(candidate)) continue;
        // Both the initial bottom bar and the selected-area action menu stay
        // visible and show the same name resolved from AreaActionMenuConfig.
        UIControl *control = controls[i];
        control.hidden = NO;
        NSString *title = actionNames[candidate];
        UILabel *label = labels[i];
        if (title.length && [label isKindOfClass:UILabel.class] && ![label.text isEqualToString:title])
            label.text = title;
    }
}

static void wuqin_menurefresh_reloadPluginsUI(id self, SEL command) {
    wuqin_menurefresh_syncPluginMetadata();
    if (!WuqinOriginalReloadPluginsUI) return;
    if (!WuqinOriginalPluginForId || ![NSThread isMainThread]) {
        WuqinOriginalReloadPluginsUI(self, command);
        return;
    }
    id previous = objc_getAssociatedObject(self, &WuqinMenuRefreshLookups);
    NSMutableArray *ids = [NSMutableArray array];
    objc_setAssociatedObject(self, &WuqinMenuRefreshLookups, ids, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        WuqinOriginalReloadPluginsUI(self, command);
    } @finally {
        objc_setAssociatedObject(self, &WuqinMenuRefreshLookups, previous, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    @try {
        wuqin_menurefresh_showTitles(self, ids);
    } @catch (NSException *exception) {
        NSLog(@"[WuqinShellXHelloBridge] Native menu titles retained (%@)", exception.name);
    }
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
    if (WuqinMenuRefreshHookInstalled) return YES;
    Class cls = NSClassFromString(@"SSAreaCaptureWindow");
    SEL selector = NSSelectorFromString(@"reloadPluginsUI");
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!wuqin_menurefresh_hasSignature(method, "v", 2)) return NO;
    SEL lookup = NSSelectorFromString(@"pluginForId:");
    Method getter = class_getInstanceMethod(cls, lookup);
    if (!WuqinOriginalPluginForId && wuqin_menurefresh_hasSignature(getter, "@", 3) &&
        wuqin_menurefresh_methodType(getter, 2, "@"))
        MSHookMessageEx(cls, lookup, (IMP)wuqin_menurefresh_pluginForId, (IMP *)&WuqinOriginalPluginForId);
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
