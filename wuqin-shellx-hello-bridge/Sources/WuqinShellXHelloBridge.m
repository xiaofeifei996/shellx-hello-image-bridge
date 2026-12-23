#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>
#include <notify.h>
#include <string.h>
#include <stdlib.h>
#import "WuqinShellXHelloBridgeStartup.h"

// Merged integration for Hello 6.8.0-8 and SHELLX 11.3.
// Native Hello image actions are registered unchanged; the separate launcher
// remains a no-argument plugin and posts exactly one Darwin notification.
@protocol WuqinShellXHelloBridgeNativePlugin <NSObject>
- (void)setMySnapperAction_:(int)action;
- (int)mySnapperAction_;
- (NSString *)pluginIdentifier;
- (void)processImage:(UIImage *)image;
- (BOOL)shouldRegister;
@end

@protocol WuqinShellXHelloBridgeNativeManager <NSObject>
+ (instancetype)sharedInstance;
- (void)registerPlugin:(id)plugin;
- (id)plugins;
@end

static WuqinShellXHelloBridgeStartupState WuqinShellXHelloBridgeStartup;
static NSMutableArray *WuqinShellXHelloBridgeRetainedActions;
static BOOL WuqinShellXHelloBridgeLauncherRegistered;
static BOOL WuqinShellXHelloBridgeLauncherPending;
static NSTimeInterval WuqinShellXHelloBridgeLastTap = -1000;
static NSUInteger WuqinShellXHelloBridgeRequestCount;
static id WuqinShellXHelloBridgeRetainedLauncher;

static BOOL wuqin_shellxhellobridge_methodType(Class cls, SEL sel,
                                                   unsigned int argument,
                                                   const char *type) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return NO;
    char *actual = argument == 0 ? method_copyReturnType(method)
                                : method_copyArgumentType(method, argument);
    BOOL match = actual && strcmp(actual, type) == 0;
    free(actual);
    return match;
}

static BOOL wuqin_shellxhellobridge_nativeClassIsSupported(Class cls) {
    return cls &&
        wuqin_shellxhellobridge_methodType(cls, @selector(processImage:), 0, "v") &&
        wuqin_shellxhellobridge_methodType(cls, @selector(processImage:), 2, "@") &&
        wuqin_shellxhellobridge_methodType(cls, @selector(mySnapperAction_), 0, "i") &&
        wuqin_shellxhellobridge_methodType(cls, @selector(setMySnapperAction_:), 0, "v") &&
        wuqin_shellxhellobridge_methodType(cls, @selector(setMySnapperAction_:), 2, "i") &&
        wuqin_shellxhellobridge_methodType(cls, @selector(pluginIdentifier), 0, "@");
}

static NSSet<NSString *> *wuqin_shellxhellobridge_existingIDs(id collection) {
    NSArray *values = nil;
    if ([collection isKindOfClass:[NSDictionary class]]) {
        values = [collection allValues];
    } else if ([collection isKindOfClass:[NSArray class]]) {
        values = collection;
    } else if ([collection isKindOfClass:[NSSet class]]) {
        values = [collection allObjects];
    } else {
        return nil; // Unknown manager contract: fail closed.
    }
    NSMutableSet *ids = [NSMutableSet set];
    for (id plugin in values) {
        if (![plugin respondsToSelector:@selector(pluginIdentifier)]) continue;
        id identifier = [(id<WuqinShellXHelloBridgeNativePlugin>)plugin pluginIdentifier];
        if ([identifier isKindOfClass:[NSString class]] && [identifier length]) {
            [ids addObject:identifier];
        }
    }
    return ids;
}

static BOOL wuqin_shellxhellobridge_launcherAvailable(void) {
    Class cls = NSClassFromString(@"JRCTXM");
    Method method = cls ? class_getClassMethod(cls, NSSelectorFromString(@"UEPXOD:")) : NULL;
    if (!method || method_getNumberOfArguments(method) != 3) return NO;
    char type[8] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'v') return NO;
    method_getArgumentType(method, 2, type, sizeof(type));
    return type[0] == '@';
}

static BOOL wuqin_shellxhellobridge_containsLauncher(id collection) {
    NSArray *values = nil;
    if ([collection isKindOfClass:[NSArray class]]) values = collection;
    else if ([collection isKindOfClass:[NSDictionary class]]) values = [collection allValues];
    else if ([collection isKindOfClass:[NSSet class]]) values = [collection allObjects];
    else return NO;
    for (id plugin in values) {
        if (![plugin respondsToSelector:@selector(pluginIdentifier)]) continue;
        id identifier = [plugin pluginIdentifier];
        if ([identifier isKindOfClass:[NSString class]] &&
            [identifier isEqualToString:@"com.axs.shellxhellolauncher.open"]) return YES;
    }
    return NO;
}

static void wuqin_shellxhellobridge_requestScreenshotUI(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            wuqin_shellxhellobridge_requestScreenshotUI();
        });
        return;
    }
    if (!wuqin_shellxhellobridge_launcherAvailable()) {
        NSLog(@"[WuqinShellXHelloBridge] Hello interface unavailable; request not sent");
        return;
    }
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (WuqinShellXHelloBridgeLauncherPending ||
        now - WuqinShellXHelloBridgeLastTap < 0.0) return;
    WuqinShellXHelloBridgeLauncherPending = YES;
    WuqinShellXHelloBridgeLastTap = now;
    NSUInteger request = ++WuqinShellXHelloBridgeRequestCount;
    // SHELLX owns native teardown. Keep the 0ms asynchronous main-queue handoff.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        uint32_t status = notify_post("cn.zqbb.hello.keyboard.ai.screenshot.notif");
        WuqinShellXHelloBridgeLauncherPending = NO;
        NSLog(@"[WuqinShellXHelloBridge] request=%lu notify_status=%u (not a UI result)",
              (unsigned long)request, status);
    });
}

@interface WuqinShellXHelloBridgeLauncherPlugin : NSObject
@end

@implementation WuqinShellXHelloBridgeLauncherPlugin
- (BOOL)removeSnapAfterProcessing { return YES; }
- (UIImage *)image { return [UIImage systemImageNamed:@"viewfinder"]; }
- (UIImage *)imageForMenuAndSettings { return [self image]; }
- (NSString *)pluginIdentifier { return @"com.axs.shellxhellolauncher.open"; }
- (BOOL)shouldRegister { return wuqin_shellxhellobridge_launcherAvailable(); }
- (BOOL)showInSettings { return YES; }
- (BOOL)disabledInitially { return NO; }
- (NSString *)name { return @"Hello 截图"; }
- (NSString *)info { return @"关闭 SHELLX 后请求 Hello 自有截图界面（测试入口）"; }
- (NSString *)tweakIdentifier { return @"com.wuqin.shellxhellobridge"; }
- (NSString *)email { return @""; }
- (NSString *)twitter { return @""; }
- (NSString *)website { return @""; }
- (NSString *)developer { return @"wuqin"; }
- (BOOL)isBottomPlugin { return YES; }
- (void)bottomPluginActionTapped { wuqin_shellxhellobridge_requestScreenshotUI(); }
// Deliberately no image-processing selector implementation.
@end

static void wuqin_shellxhellobridge_registerImageActions(
    id<WuqinShellXHelloBridgeNativeManager> manager) {
    Class helloClass = NSClassFromString(@"TBPJTG");
    if (!wuqin_shellxhellobridge_nativeClassIsSupported(helloClass)) return;
    id collection = [manager plugins];
    NSSet *existing = wuqin_shellxhellobridge_existingIDs(collection);
    if (!existing) return;
    for (int action = 1; action <= 4; action++) {
        unsigned stage = 1u << (action - 1);
        if (wuqin_shellxhellobridge_startupReady(&WuqinShellXHelloBridgeStartup, stage)) continue;
        NSString *identifier = [NSString stringWithFormat:@"cn.zqbb.snapper3.plugin.ai.action.%d", action];
        if ([existing containsObject:identifier]) {
            NSArray *values = [collection isKindOfClass:NSDictionary.class] ? [collection allValues]
                : ([collection isKindOfClass:NSSet.class] ? [collection allObjects] : collection);
            for (id value in values) {
                if (![value isKindOfClass:helloClass]) continue;
                id<WuqinShellXHelloBridgeNativePlugin> plugin = value;
                if ([plugin mySnapperAction_] != action || ![[plugin pluginIdentifier] isEqual:identifier]) continue;
                if ([plugin respondsToSelector:@selector(shouldRegister)] && ![plugin shouldRegister]) break;
                if (!WuqinShellXHelloBridgeRetainedActions)
                    WuqinShellXHelloBridgeRetainedActions = [NSMutableArray array];
                [WuqinShellXHelloBridgeRetainedActions addObject:plugin];
                WuqinShellXHelloBridgeStartup.completed |= stage;
                break;
            }
            continue; // Never register a duplicate ID, even if its owner is unsupported.
        }
        // Only unfinished slots get a candidate. Authorization failures remain
        // retryable; do not retain or permanently cache a rejected candidate.
        id<WuqinShellXHelloBridgeNativePlugin> plugin = [[helloClass alloc] init];
        [plugin setMySnapperAction_:action];
        if ([plugin mySnapperAction_] != action ||
            ![[plugin pluginIdentifier] isEqual:identifier]) continue;
        if ([plugin respondsToSelector:@selector(shouldRegister)] &&
            ![plugin shouldRegister]) continue;
        [manager registerPlugin:plugin];
        NSSet *after = wuqin_shellxhellobridge_existingIDs([manager plugins]);
        if (!after) return;
        if ([after containsObject:identifier]) {
            if (!WuqinShellXHelloBridgeRetainedActions)
                WuqinShellXHelloBridgeRetainedActions = [NSMutableArray array];
            [WuqinShellXHelloBridgeRetainedActions addObject:plugin];
            WuqinShellXHelloBridgeStartup.completed |= stage;
            NSLog(@"[WuqinShellXHelloBridge] Registered native image action %d", action);
        }
    }
}

static void wuqin_shellxhellobridge_registerLauncher(
    id<WuqinShellXHelloBridgeNativeManager> manager) {
    if (WuqinShellXHelloBridgeLauncherRegistered ||
        !wuqin_shellxhellobridge_launcherAvailable()) return;
    id collection = [manager plugins];
    if (![collection isKindOfClass:[NSArray class]] &&
        ![collection isKindOfClass:[NSDictionary class]] &&
        ![collection isKindOfClass:[NSSet class]]) return;
    if (wuqin_shellxhellobridge_containsLauncher(collection)) {
        WuqinShellXHelloBridgeLauncherRegistered = YES;
        return;
    }
    WuqinShellXHelloBridgeLauncherPlugin *plugin =
        [WuqinShellXHelloBridgeLauncherPlugin new];
    if (![plugin shouldRegister]) return;
    [manager registerPlugin:plugin];
    if (wuqin_shellxhellobridge_containsLauncher([manager plugins])) {
        WuqinShellXHelloBridgeRetainedLauncher = plugin;
        WuqinShellXHelloBridgeLauncherRegistered = YES;
        NSLog(@"[WuqinShellXHelloBridge] independent launcher entry registered");
    }
}

extern BOOL wuqin_shellxhellobridge_installURLRouting(void (*request)(void));
extern BOOL wuqin_shellxhellobridge_installSettingsCommand(void);
extern BOOL wuqin_shellxhellobridge_installSettingsNames(void);
extern BOOL wuqin_shellxhellobridge_installPluginNameRefresh(void);

static void wuqin_shellxhellobridge_registerAll(void) {
    NSCAssert([NSThread isMainThread], @"Registration must run on the main queue");
    if ([[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.Preferences"]) {
        if (!wuqin_shellxhellobridge_startupReady(&WuqinShellXHelloBridgeStartup, WuqinShellXHelloBridgeStartupCommand) &&
            wuqin_shellxhellobridge_installSettingsCommand())
            WuqinShellXHelloBridgeStartup.completed |= WuqinShellXHelloBridgeStartupCommand;
        if (!wuqin_shellxhellobridge_startupReady(&WuqinShellXHelloBridgeStartup, WuqinShellXHelloBridgeStartupNames) &&
            wuqin_shellxhellobridge_installSettingsNames())
            WuqinShellXHelloBridgeStartup.completed |= WuqinShellXHelloBridgeStartupNames;
    }
    if (![[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    // Hook and notification readiness are independent of native plugin readiness.
    if (!wuqin_shellxhellobridge_startupReady(&WuqinShellXHelloBridgeStartup, WuqinShellXHelloBridgeStartupMenu) &&
        wuqin_shellxhellobridge_installPluginNameRefresh())
        WuqinShellXHelloBridgeStartup.completed |= WuqinShellXHelloBridgeStartupMenu;
    if (!wuqin_shellxhellobridge_startupReady(&WuqinShellXHelloBridgeStartup, WuqinShellXHelloBridgeStartupURL) &&
        wuqin_shellxhellobridge_installURLRouting(wuqin_shellxhellobridge_requestScreenshotUI))
        WuqinShellXHelloBridgeStartup.completed |= WuqinShellXHelloBridgeStartupURL;
    const unsigned plugins = WuqinShellXHelloBridgeStartupLauncher - 1u;
    if (wuqin_shellxhellobridge_startupReady(&WuqinShellXHelloBridgeStartup,
                                           plugins | WuqinShellXHelloBridgeStartupLauncher)) return;
    Class managerClass = NSClassFromString(@"SHELLXPluginManager");
    if (![managerClass respondsToSelector:@selector(sharedInstance)]) return;
    @try {
        id<WuqinShellXHelloBridgeNativeManager> manager =
            [(Class<WuqinShellXHelloBridgeNativeManager>)managerClass sharedInstance];
        if (!manager || ![manager respondsToSelector:@selector(registerPlugin:)] ||
            ![manager respondsToSelector:@selector(plugins)]) return;
        if (!wuqin_shellxhellobridge_startupReady(&WuqinShellXHelloBridgeStartup, plugins))
            wuqin_shellxhellobridge_registerImageActions(manager);
        if (!wuqin_shellxhellobridge_startupReady(&WuqinShellXHelloBridgeStartup, WuqinShellXHelloBridgeStartupLauncher)) {
            wuqin_shellxhellobridge_registerLauncher(manager);
            if (WuqinShellXHelloBridgeLauncherRegistered)
                WuqinShellXHelloBridgeStartup.completed |= WuqinShellXHelloBridgeStartupLauncher;
        }
    } @catch (NSException *exception) {
        NSLog(@"[WuqinShellXHelloBridge] Registration stopped (%@)", exception.name);
    }
}

static void wuqin_shellxhellobridge_scheduleNextStartup(void) {
    double delay;
    if (!wuqin_shellxhellobridge_startupNext(&WuqinShellXHelloBridgeStartup,
                                            NSProcessInfo.processInfo.systemUptime, &delay)) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @autoreleasepool {
            wuqin_shellxhellobridge_registerAll();
            // Only the previous attempt can enqueue its successor. No dormant
            // 2/5/12/30-second callbacks remain once all required work succeeds.
            wuqin_shellxhellobridge_scheduleNextStartup();
        }
    });
}

__attribute__((constructor)) static void wuqin_shellxhellobridge_initialize(void) {
    @autoreleasepool {
        NSString *host = [NSBundle mainBundle].bundleIdentifier;
        unsigned required = [host isEqualToString:@"com.apple.springboard"]
            ? WuqinShellXHelloBridgeStartupSpringBoard
            : ([host isEqualToString:@"com.apple.Preferences"]
                ? WuqinShellXHelloBridgeStartupPreferences : 0);
        WuqinShellXHelloBridgeStartup = (WuqinShellXHelloBridgeStartupState){
            .required = required, .startedAt = NSProcessInfo.processInfo.systemUptime
        };
        wuqin_shellxhellobridge_scheduleNextStartup();
    }
}
