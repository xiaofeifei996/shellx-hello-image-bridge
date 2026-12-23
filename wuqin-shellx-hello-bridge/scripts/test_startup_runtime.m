// Host-only: real registration entry + constructor, fake queue/dependencies.
// Compile this translation unit, not a rewritten copy of registration logic.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>
#include <notify.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static NSString *WuqinStartupHost, *WuqinStartupMode;
static dispatch_block_t WuqinStartupPending;
static NSMutableArray *WuqinStartupItems;
static unsigned WuqinStartupCreated[4], WuqinStartupAuthorized[4], WuqinStartupSubmitted[4];
static unsigned WuqinStartupChecks, WuqinStartupEnqueued;
static unsigned WuqinStartupShared, WuqinStartupLauncherCount, WuqinStartupNotifies;
static unsigned WuqinStartupMenuCalls, WuqinStartupURLCalls, WuqinStartupCommandCalls, WuqinStartupNamesCalls;
static BOOL WuqinStartupDenied[4];

static void WuqinStartupCheck(BOOL ok, const char *label) {
    if (!ok) { fprintf(stderr, "FAIL startup: %s\n", label); exit(1); }
    WuqinStartupChecks++;
}
@interface WuqinStartupNative : NSObject
@property(nonatomic) int slot;
@end
@implementation WuqinStartupNative
- (void)setMySnapperAction_:(int)value { self.slot = value; WuqinStartupCreated[value - 1]++; }
- (int)mySnapperAction_ { return self.slot; }
- (NSString *)pluginIdentifier { return [NSString stringWithFormat:@"cn.zqbb.snapper3.plugin.ai.action.%d", self.slot]; }
- (BOOL)shouldRegister {
    WuqinStartupAuthorized[self.slot - 1]++;
    return !WuqinStartupDenied[self.slot - 1];
}
- (void)processImage:(UIImage *)image { (void)image; WuqinStartupCheck(NO, "must not process an image during registration"); }
@end
@interface WuqinStartupManager : NSObject
+ (instancetype)sharedInstance;
- (void)registerPlugin:(id)plugin;
- (id)plugins;
@end
@implementation WuqinStartupManager
+ (instancetype)sharedInstance {
    WuqinStartupShared++;
    if ([WuqinStartupMode isEqual:@"manager-nil"]) return nil;
    static WuqinStartupManager *manager;
    if (!manager) manager = [self new];
    return manager;
}
- (id)plugins { return [WuqinStartupMode isEqual:@"bad-collection"] ? @42 : [WuqinStartupItems copy]; }
- (void)registerPlugin:(id)plugin {
    if ([plugin isKindOfClass:WuqinStartupNative.class]) {
        int slot = [(WuqinStartupNative *)plugin slot];
        WuqinStartupSubmitted[slot - 1]++;
        if (slot == 2 && [WuqinStartupMode isEqual:@"manager-reject"]) return;
    } else WuqinStartupLauncherCount++;
    [WuqinStartupItems addObject:plugin];
}
@end
@interface WuqinStartupLauncher : NSObject
+ (void)UEPXOD:(id)value;
@end
@implementation WuqinStartupLauncher
+ (void)UEPXOD:(id)value { (void)value; WuqinStartupCheck(NO, "must not launch screenshot UI"); }
@end
@implementation UIImage
+ (UIImage *)systemImageNamed:(NSString *)name { (void)name; return [self new]; }
@end

static Class WuqinStartupResolve(NSString *name) {
    if ([name isEqual:@"SHELLXPluginManager"]) return [WuqinStartupMode isEqual:@"manager-missing"] ? Nil : WuqinStartupManager.class;
    if ([name isEqual:@"TBPJTG"]) return [WuqinStartupMode isEqual:@"native-missing"] ? Nil : WuqinStartupNative.class;
    if ([name isEqual:@"JRCTXM"]) return [WuqinStartupMode isEqual:@"launcher-missing"] ? Nil : WuqinStartupLauncher.class;
    return NSClassFromString(name);
}
static void WuqinStartupAsync(dispatch_queue_t queue, dispatch_block_t block) {
    WuqinStartupCheck(queue == dispatch_get_main_queue(), "main queue only");
    WuqinStartupCheck(WuqinStartupEnqueued == 0, "no additional startup work");
    WuqinStartupPending = [block copy];
    WuqinStartupEnqueued++;
}
static void WuqinStartupAfter(dispatch_time_t when, dispatch_queue_t queue, dispatch_block_t block) {
    (void)when; (void)queue; (void)block;
    WuqinStartupCheck(NO, "startup must never schedule a delayed callback");
}
// The automatic pre-main constructor sees no host. Invoke the real entry once
// with the test bundle set in main, without replacing methods on NSBundle.
@interface WuqinStartupBundle : NSObject
+ (instancetype)mainBundle;
- (NSString *)bundleIdentifier;
@end
@implementation WuqinStartupBundle
+ (instancetype)mainBundle { return [self new]; }
- (NSString *)bundleIdentifier { return WuqinStartupHost; }
@end
#define NSBundle WuqinStartupBundle
#define NSClassFromString WuqinStartupResolve
#define dispatch_async WuqinStartupAsync
#define dispatch_after WuqinStartupAfter
#include "../Sources/WuqinShellXHelloBridge.m"
#undef NSBundle
#undef NSClassFromString
#undef dispatch_async
#undef dispatch_after

BOOL wuqin_shellxhellobridge_installPluginNameRefresh(void) {
    WuqinStartupMenuCalls++; return ![WuqinStartupMode isEqual:@"menu-missing"];
}
BOOL wuqin_shellxhellobridge_installURLRouting(void (*request)(void)) {
    WuqinStartupCheck(request == wuqin_shellxhellobridge_requestScreenshotUI, "shared URL requester retained");
    WuqinStartupURLCalls++; return ![WuqinStartupMode isEqual:@"url-missing"];
}
BOOL wuqin_shellxhellobridge_installSettingsCommand(void) {
    WuqinStartupCommandCalls++;
    return ![WuqinStartupMode isEqual:@"preferences-command-missing"] && ![WuqinStartupMode isEqual:@"preferences-both-missing"];
}
BOOL wuqin_shellxhellobridge_installSettingsNames(void) {
    WuqinStartupNamesCalls++;
    return ![WuqinStartupMode isEqual:@"preferences-names-missing"] && ![WuqinStartupMode isEqual:@"preferences-both-missing"];
}
uint32_t notify_post(const char *name) { (void)name; WuqinStartupNotifies++; return NOTIFY_STATUS_OK; }

@interface WuqinStartupBuiltin : NSObject
- (NSString *)pluginIdentifier;
@end
@implementation WuqinStartupBuiltin
- (NSString *)pluginIdentifier { return @"translate"; }
@end
@interface WuqinStartupForeign : NSObject
@end
@implementation WuqinStartupForeign
- (NSString *)pluginIdentifier { return @"cn.zqbb.snapper3.plugin.ai.action.4"; }
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *mode = argc > 1 ? @(argv[1]) : @"immediate";
        WuqinStartupMode = mode;
        BOOL prefs = [mode hasPrefix:@"preferences"];
        BOOL springboard = !prefs && ![mode isEqual:@"other-host"];
        WuqinStartupHost = prefs ? @"com.apple.Preferences" : (springboard ? @"com.apple.springboard" : @"com.example.other");
        WuqinStartupItems = [NSMutableArray array];
        id builtin = [WuqinStartupBuiltin new];
        [WuqinStartupItems addObject:builtin];
        for (int slot = 1; slot <= 4; slot++) {
            WuqinStartupDenied[slot - 1] = [mode isEqual:@"deny-all"] ||
                [mode isEqual:[NSString stringWithFormat:@"deny-%d", slot]] ||
                (slot == 4 && [mode isEqual:@"existing-denied"]);
        }
        BOOL existing = [mode isEqual:@"already-present"] || [mode hasPrefix:@"existing-"];
        if (existing) {
            for (int slot = 1; slot <= 4; slot++) {
                if (slot == 4 && [mode isEqual:@"existing-foreign"]) {
                    [WuqinStartupItems addObject:[WuqinStartupForeign new]]; continue;
                }
                WuqinStartupNative *native = [WuqinStartupNative new];
                [native setMySnapperAction_:slot]; [WuqinStartupItems addObject:native];
                WuqinStartupCreated[slot - 1] = 0;
            }
            [WuqinStartupItems addObject:[WuqinShellXHelloBridgeLauncherPlugin new]];
        }
        unsigned jobs = springboard || prefs ? 1u : 0u;
        wuqin_shellxhellobridge_initialize();
        WuqinStartupCheck(WuqinStartupEnqueued == jobs, "one job for each supported host, zero otherwise");
        WuqinStartupCheck(!WuqinStartupShared && !WuqinStartupCommandCalls && !WuqinStartupNamesCalls &&
                          !WuqinStartupMenuCalls && !WuqinStartupURLCalls, "registration is not synchronous");
        if (jobs) {
            dispatch_block_t block = WuqinStartupPending;
            WuqinStartupPending = nil;
            WuqinStartupCheck(block != nil, "one runnable registration block");
            block();
        }
        WuqinStartupCheck(WuqinStartupEnqueued == jobs && !WuqinStartupPending, "no successor on success or failure");
        WuqinStartupCheck(WuqinStartupNotifies == 0, "registration never posts screenshot request");
        WuqinStartupCheck(WuqinStartupItems.firstObject == builtin &&
            [[builtin pluginIdentifier] isEqual:@"translate"], "built-in translation untouched");
        WuqinStartupCheck(WuqinStartupCommandCalls == (prefs ? 1u : 0u), "settings command count");
        WuqinStartupCheck(WuqinStartupNamesCalls == (prefs ? 1u : 0u), "settings names count");
        WuqinStartupCheck(WuqinStartupMenuCalls == (springboard ? 1u : 0u), "menu count");
        WuqinStartupCheck(WuqinStartupURLCalls == (springboard ? 1u : 0u), "URL count");
        BOOL lookup = springboard && ![mode isEqual:@"manager-missing"];
        WuqinStartupCheck(WuqinStartupShared == (lookup ? 1u : 0u), "one manager lookup at most");
        BOOL usable = lookup && ![mode isEqual:@"manager-nil"] && ![mode isEqual:@"bad-collection"];
        BOOL nativeReady = usable && ![mode isEqual:@"native-missing"];
        unsigned expectedRetained = 0;
        for (unsigned slot = 0; slot < 4; slot++) {
            BOOL candidate = nativeReady && !existing;
            BOOL validType = nativeReady && !(slot == 3 && [mode isEqual:@"existing-foreign"]);
            BOOL allowed = validType && !WuqinStartupDenied[slot];
            BOOL accepted = allowed && !(slot == 1 && [mode isEqual:@"manager-reject"]);
            WuqinStartupCheck(WuqinStartupCreated[slot] == (candidate ? 1u : 0u), "no duplicate candidate");
            WuqinStartupCheck(WuqinStartupAuthorized[slot] == (validType ? 1u : 0u), "authorization checked once");
            WuqinStartupCheck(WuqinStartupSubmitted[slot] == (candidate && allowed ? 1u : 0u), "one authorized submission at most");
            if (accepted) expectedRetained++;
            if (existing && accepted)
                WuqinStartupCheck([WuqinShellXHelloBridgeRetainedActions containsObject:WuqinStartupItems[slot + 1]], "keep original native object");
        }
        BOOL launcher = usable && !existing && ![mode isEqual:@"launcher-missing"];
        WuqinStartupCheck(WuqinStartupLauncherCount == (launcher ? 1u : 0u), "independent launcher registration");
        WuqinStartupCheck((WuqinShellXHelloBridgeRetainedLauncher != nil) == launcher, "only retain a new accepted launcher");
        WuqinStartupCheck(WuqinShellXHelloBridgeRetainedActions.count == expectedRetained, "only retain accepted actions");
        printf("PASS host startup runtime %s: %u assertions (single pass/mock dependencies; not iOS/UI)\n",
               mode.UTF8String, WuqinStartupChecks);
    }
    return 0;
}
