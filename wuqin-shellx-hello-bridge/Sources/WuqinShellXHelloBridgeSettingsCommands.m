#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <substrate.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>

// SHELLX 11.3 builds the "调用指令" action sheet inside the delayed-loaded
// ScreenshotShellPrefs bundle. Only extend that exact sheet while its native
// showURLSchemes method is executing; do not replace its list or touch prefs.
static NSString * const WuqinShellXHelloBridgeCommandURL = @"prefs://root=shellx_hello";
static NSString * const WuqinShellXHelloBridgeCommandTitle =
    @"Hello 截图：prefs://root=shellx_hello";
static NSString * const WuqinShellXHelloBridgeSheetTitle = @"调用指令";
static NSString * const WuqinShellXHelloBridgeSheetMessage = @"点击直接复制对应URL指令。";
static NSString * const WuqinShellXHelloBridgeCopiedTitle = @"已复制";
static NSString * const WuqinShellXHelloBridgeCopiedButton = @"嗯嗯";

static __unsafe_unretained id WuqinShellXHelloBridgeActiveCommandController;
static IMP WuqinShellXHelloBridgeOriginalShowURLSchemes;
static void (*WuqinShellXHelloBridgeOriginalAddAction)(id, SEL, UIAlertAction *);
static BOOL WuqinShellXHelloBridgeShowHookInstalled;
static BOOL WuqinShellXHelloBridgeAddActionHookInstalled;
static id WuqinShellXHelloBridgeBundleObserver;
static const void *WuqinShellXHelloBridgeCommandAddedKey =
    &WuqinShellXHelloBridgeCommandAddedKey;

static BOOL wuqin_shellxhellobridge_methodHasType(Method method, unsigned int index,
                                                  const char *expected) {
    if (!method) return NO;
    char *actual = index == UINT_MAX ? method_copyReturnType(method)
                                    : method_copyArgumentType(method, index);
    BOOL matches = actual && strcmp(actual, expected) == 0;
    free(actual);
    return matches;
}

static Method wuqin_shellxhellobridge_ownMethod(Class cls, SEL selector) {
    if (!cls || !selector) return NULL;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    Method found = NULL;
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(methods[i]) == selector) {
            found = methods[i];
            break;
        }
    }
    free(methods);
    return found;
}

static BOOL wuqin_shellxhellobridge_isTargetSheet(UIAlertController *alert) {
    Class alertClass = objc_getClass("UIAlertController");
    return alertClass && [alert isKindOfClass:alertClass] &&
        alert.preferredStyle == UIAlertControllerStyleActionSheet &&
        [alert.title isEqualToString:WuqinShellXHelloBridgeSheetTitle] &&
        [alert.message isEqualToString:WuqinShellXHelloBridgeSheetMessage];
}

static BOOL wuqin_shellxhellobridge_hasActionTitle(UIAlertController *alert,
                                                       NSString *title) {
    for (UIAlertAction *action in alert.actions) {
        if ([action.title isEqualToString:title]) return YES;
    }
    return NO;
}

static void wuqin_shellxhellobridge_addAction(id alert, SEL command,
                                              UIAlertAction *action) {
    if (!WuqinShellXHelloBridgeOriginalAddAction) return;
    id presenter = WuqinShellXHelloBridgeActiveCommandController;
    BOOL isCancel = [action isKindOfClass:[UIAlertAction class]] &&
        action.style == UIAlertActionStyleCancel;
    BOOL canInsert = presenter && wuqin_shellxhellobridge_isTargetSheet(alert) &&
        isCancel && !objc_getAssociatedObject(alert,
                                               WuqinShellXHelloBridgeCommandAddedKey) &&
        !wuqin_shellxhellobridge_hasActionTitle(alert,
            WuqinShellXHelloBridgeCommandTitle);
    if (canInsert) {
        objc_setAssociatedObject(alert, WuqinShellXHelloBridgeCommandAddedKey,
                                 @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIViewController *weakPresenter = presenter;
        NSString *url = WuqinShellXHelloBridgeCommandURL;
        UIAlertAction *helloAction = [UIAlertAction
            actionWithTitle:WuqinShellXHelloBridgeCommandTitle
            style:UIAlertActionStyleDefault
            handler:^(__unused UIAlertAction *selectedAction) {
                [UIPasteboard generalPasteboard].string = url;
                UIViewController *strongPresenter = weakPresenter;
                Class alertClass = objc_getClass("UIAlertController");
                if (!strongPresenter || !alertClass) return;
                UIAlertController *copied = [alertClass
                    alertControllerWithTitle:WuqinShellXHelloBridgeCopiedTitle
                    message:url
                    preferredStyle:UIAlertControllerStyleAlert];
                [copied addAction:[UIAlertAction
                    actionWithTitle:WuqinShellXHelloBridgeCopiedButton
                    style:UIAlertActionStyleCancel
                    handler:nil]];
                [strongPresenter presentViewController:copied
                                               animated:YES
                                             completion:nil];
            }];
        if (helloAction) {
            // Insert before SHELLX's native cancel action, preserving row order.
            WuqinShellXHelloBridgeOriginalAddAction(alert, command, helloAction);
        }
    }
    WuqinShellXHelloBridgeOriginalAddAction(alert, command, action);
}

static void wuqin_shellxhellobridge_showURLSchemes(id self, SEL command) {
    if (!WuqinShellXHelloBridgeOriginalShowURLSchemes) return;
    if (![NSThread isMainThread]) {
        ((void (*)(id, SEL))WuqinShellXHelloBridgeOriginalShowURLSchemes)(self, command);
        return;
    }
    id previous = WuqinShellXHelloBridgeActiveCommandController;
    WuqinShellXHelloBridgeActiveCommandController = self;
    @try {
        ((void (*)(id, SEL))WuqinShellXHelloBridgeOriginalShowURLSchemes)(self, command);
    } @finally {
        WuqinShellXHelloBridgeActiveCommandController = previous;
    }
}

static BOOL wuqin_shellxhellobridge_installAddActionHook(void) {
    if (WuqinShellXHelloBridgeAddActionHookInstalled) return YES;
    Class alertClass = objc_getClass("UIAlertController");
    SEL selector = @selector(addAction:);
    Method method = wuqin_shellxhellobridge_ownMethod(alertClass, selector);
    if (!method || method_getNumberOfArguments(method) != 3 ||
        !wuqin_shellxhellobridge_methodHasType(method, UINT_MAX, "v") ||
        !wuqin_shellxhellobridge_methodHasType(method, 0, "@") ||
        !wuqin_shellxhellobridge_methodHasType(method, 1, ":") ||
        !wuqin_shellxhellobridge_methodHasType(method, 2, "@")) return NO;
    MSHookMessageEx(alertClass, selector,
                    (IMP)wuqin_shellxhellobridge_addAction,
                    (IMP *)&WuqinShellXHelloBridgeOriginalAddAction);
    WuqinShellXHelloBridgeAddActionHookInstalled =
        WuqinShellXHelloBridgeOriginalAddAction != NULL;
    return WuqinShellXHelloBridgeAddActionHookInstalled;
}

static BOOL wuqin_shellxhellobridge_installShowHook(void) {
    if (WuqinShellXHelloBridgeShowHookInstalled) return YES;
    Class cls = objc_getClass("SSAreaSettingsController");
    SEL selector = NSSelectorFromString(@"showURLSchemes");
    Method method = wuqin_shellxhellobridge_ownMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 2 ||
        !wuqin_shellxhellobridge_methodHasType(method, UINT_MAX, "v") ||
        !wuqin_shellxhellobridge_methodHasType(method, 0, "@") ||
        !wuqin_shellxhellobridge_methodHasType(method, 1, ":")) return NO;
    MSHookMessageEx(cls, selector,
                    (IMP)wuqin_shellxhellobridge_showURLSchemes,
                    &WuqinShellXHelloBridgeOriginalShowURLSchemes);
    WuqinShellXHelloBridgeShowHookInstalled =
        WuqinShellXHelloBridgeOriginalShowURLSchemes != NULL;
    return WuqinShellXHelloBridgeShowHookInstalled;
}

static BOOL wuqin_shellxhellobridge_isPreferencesHost(void) {
    return [[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.Preferences"];
}

static void wuqin_shellxhellobridge_tryInstallSettingsHooks(void) {
    if (!wuqin_shellxhellobridge_isPreferencesHost()) return;
    wuqin_shellxhellobridge_installAddActionHook();
    wuqin_shellxhellobridge_installShowHook();
    if (WuqinShellXHelloBridgeShowHookInstalled &&
        WuqinShellXHelloBridgeAddActionHookInstalled &&
        WuqinShellXHelloBridgeBundleObserver) {
        [[NSNotificationCenter defaultCenter]
            removeObserver:WuqinShellXHelloBridgeBundleObserver];
        WuqinShellXHelloBridgeBundleObserver = nil;
    }
}

BOOL wuqin_shellxhellobridge_installSettingsCommand(void) {
    if (!wuqin_shellxhellobridge_isPreferencesHost()) return NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        WuqinShellXHelloBridgeBundleObserver =
            [[NSNotificationCenter defaultCenter]
                addObserverForName:NSBundleDidLoadNotification
                            object:nil
                             queue:[NSOperationQueue mainQueue]
                        usingBlock:^(__unused NSNotification *notification) {
                wuqin_shellxhellobridge_tryInstallSettingsHooks();
            }];
    });
    wuqin_shellxhellobridge_tryInstallSettingsHooks();
    return WuqinShellXHelloBridgeShowHookInstalled && WuqinShellXHelloBridgeAddActionHookInstalled;
}
