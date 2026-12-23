// Host-only: real registration entry + constructor, fake clock/queue/dependencies.
// Compile this translation unit, not a rewritten copy of registration logic.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>
#include <notify.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static double WuqinStartupNow, WuqinStartupManagerAt, WuqinStartupNativeAt;
static double WuqinStartupLauncherAt, WuqinStartupMenuAt, WuqinStartupURLAt;
static double WuqinStartupCommandAt, WuqinStartupNamesAt, WuqinStartupFourthAt;
static NSString *WuqinStartupHost;
static NSMutableArray<NSDictionary *> *WuqinStartupQueue;
static NSMutableArray *WuqinStartupItems;
static unsigned WuqinStartupCreated[4], WuqinStartupRegistered[4];
static unsigned WuqinStartupChecks, WuqinStartupEnqueued, WuqinStartupPumped;
static unsigned WuqinStartupShared, WuqinStartupLauncherCount, WuqinStartupNotifies;
static unsigned WuqinStartupMenuCalls, WuqinStartupURLCalls, WuqinStartupCommandCalls, WuqinStartupNamesCalls;
static BOOL WuqinStartupRejectFourth, WuqinStartupBadCollection;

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
- (BOOL)shouldRegister { return self.slot != 4 || WuqinStartupRejectFourth || WuqinStartupNow >= WuqinStartupFourthAt; }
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
    static WuqinStartupManager *manager;
    if (!manager) manager = [self new];
    return manager;
}
- (id)plugins { return WuqinStartupBadCollection ? @42 : [WuqinStartupItems copy]; }
- (void)registerPlugin:(id)plugin {
    if ([plugin isKindOfClass:WuqinStartupNative.class]) {
        int slot = [(WuqinStartupNative *)plugin slot];
        if (slot == 4 && WuqinStartupRejectFourth && WuqinStartupNow < WuqinStartupFourthAt) return;
        WuqinStartupRegistered[slot - 1]++;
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
    if ([name isEqual:@"SHELLXPluginManager"]) return WuqinStartupNow >= WuqinStartupManagerAt ? WuqinStartupManager.class : Nil;
    if ([name isEqual:@"TBPJTG"]) return WuqinStartupNow >= WuqinStartupNativeAt ? WuqinStartupNative.class : Nil;
    if ([name isEqual:@"JRCTXM"]) return WuqinStartupNow >= WuqinStartupLauncherAt ? WuqinStartupLauncher.class : Nil;
    return NSClassFromString(name);
}
static dispatch_time_t WuqinStartupTime(dispatch_time_t when, int64_t delta) {
    (void)when;
    return (dispatch_time_t)(WuqinStartupNow * NSEC_PER_SEC) + delta;
}
static void WuqinStartupAfter(dispatch_time_t when, dispatch_queue_t queue, dispatch_block_t block) {
    WuqinStartupCheck(queue == dispatch_get_main_queue(), "main queue only");
    WuqinStartupCheck(WuqinStartupQueue.count == 0, "only one successor may be queued");
    [WuqinStartupQueue addObject:@{@"at": @((double)when / NSEC_PER_SEC), @"block": [block copy]}];
    WuqinStartupEnqueued++;
}
// Use the same virtual clock as dispatch_time in this translation unit only.
// A concrete processInfo object may override the method on NSProcessInfo.
@interface WuqinStartupClock : NSObject
+ (instancetype)processInfo;
- (NSTimeInterval)systemUptime;
@end
@implementation WuqinStartupClock
+ (instancetype)processInfo { return [self new]; }
- (NSTimeInterval)systemUptime { return WuqinStartupNow; }
@end
#define NSProcessInfo WuqinStartupClock
#define NSClassFromString WuqinStartupResolve
#define dispatch_time WuqinStartupTime
#define dispatch_after WuqinStartupAfter
#include "../Sources/WuqinShellXHelloBridge.m"
#undef NSProcessInfo
#undef NSClassFromString
#undef dispatch_time
#undef dispatch_after

BOOL wuqin_shellxhellobridge_installPluginNameRefresh(void) {
    WuqinStartupMenuCalls++; return WuqinStartupNow >= WuqinStartupMenuAt;
}
BOOL wuqin_shellxhellobridge_installURLRouting(void (*request)(void)) {
    WuqinStartupCheck(request != NULL, "shared URL requester retained");
    WuqinStartupURLCalls++; return WuqinStartupNow >= WuqinStartupURLAt;
}
BOOL wuqin_shellxhellobridge_installSettingsCommand(void) {
    WuqinStartupCommandCalls++; return WuqinStartupNow >= WuqinStartupCommandAt;
}
BOOL wuqin_shellxhellobridge_installSettingsNames(void) {
    WuqinStartupNamesCalls++; return WuqinStartupNow >= WuqinStartupNamesAt;
}
uint32_t notify_post(const char *name) { (void)name; WuqinStartupNotifies++; return NOTIFY_STATUS_OK; }
static NSString *WuqinStartupBundle(id self, SEL cmd) { (void)self; (void)cmd; return WuqinStartupHost; }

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
        WuqinStartupHost = @"com.apple.springboard";
        WuqinStartupQueue = [NSMutableArray array];
        WuqinStartupItems = [NSMutableArray array];
        id builtin = [WuqinStartupBuiltin new];
        [WuqinStartupItems addObject:builtin];
        unsigned attempts = 1;
        BOOL complete = YES;
        if ([mode isEqual:@"partial-auth"] || [mode isEqual:@"partial-reject"]) {
            WuqinStartupFourthAt = 5; attempts = 3;
            WuqinStartupRejectFourth = [mode isEqual:@"partial-reject"];
        } else if ([mode isEqual:@"never-auth"]) {
            WuqinStartupFourthAt = 100; attempts = 5; complete = NO;
        } else if ([mode isEqual:@"native-late"]) {
            WuqinStartupNativeAt = 5; attempts = 3;
        } else if ([mode isEqual:@"manager-missing"]) {
            WuqinStartupManagerAt = 100; attempts = 5; complete = NO;
        } else if ([mode isEqual:@"launcher-late"]) {
            WuqinStartupLauncherAt = 12; attempts = 4;
        } else if ([mode isEqual:@"menu-late"]) {
            WuqinStartupMenuAt = 12; attempts = 4;
        } else if ([mode isEqual:@"url-late"]) {
            WuqinStartupURLAt = 5; attempts = 3;
        } else if ([mode isEqual:@"preferences"] || [mode isEqual:@"preferences-partial"] ||
                   [mode isEqual:@"preferences-missing"]) {
            WuqinStartupHost = @"com.apple.Preferences";
            if ([mode isEqual:@"preferences-partial"]) { WuqinStartupNamesAt = 5; attempts = 3; }
            if ([mode isEqual:@"preferences-missing"]) { WuqinStartupNamesAt = 100; attempts = 5; complete = NO; }
        } else if ([mode isEqual:@"bad-collection"]) {
            WuqinStartupBadCollection = YES; attempts = 5; complete = NO;
        } else if ([mode isEqual:@"other-host"]) {
            WuqinStartupHost = @"com.example.other"; attempts = 0;
        } else if ([mode isEqual:@"already-present"] || [mode isEqual:@"existing-auth-late"] ||
                   [mode isEqual:@"existing-never-auth"] || [mode isEqual:@"existing-foreign"]) {
            if ([mode isEqual:@"existing-auth-late"]) { WuqinStartupFourthAt = 5; attempts = 3; }
            if ([mode isEqual:@"existing-never-auth"]) { WuqinStartupFourthAt = 100; attempts = 5; complete = NO; }
            if ([mode isEqual:@"existing-foreign"]) { attempts = 5; complete = NO; }
            for (int slot = 1; slot <= 4; slot++) {
                if (slot == 4 && [mode isEqual:@"existing-foreign"]) {
                    [WuqinStartupItems addObject:[WuqinStartupForeign new]]; continue;
                }
                WuqinStartupNative *native = [WuqinStartupNative new];
                [native setMySnapperAction_:slot]; [WuqinStartupItems addObject:native];
                WuqinStartupCreated[slot - 1] = 0;
            }
            [WuqinStartupItems addObject:[WuqinShellXHelloBridgeLauncherPlugin new]];
        } else WuqinStartupCheck([mode isEqual:@"immediate"], "known test mode");
        method_setImplementation(class_getInstanceMethod(NSBundle.class, @selector(bundleIdentifier)), (IMP)WuqinStartupBundle);
        wuqin_shellxhellobridge_initialize();
        WuqinStartupCheck(WuqinStartupEnqueued == (attempts ? 1u : 0u), "constructor does not pre-enqueue five callbacks");
        const double times[] = {0, 2, 5, 12, 30};
        while (WuqinStartupQueue.count) {
            WuqinStartupCheck(WuqinStartupPumped < 5, "finite retry cap");
            NSDictionary *item = WuqinStartupQueue.firstObject;
            [WuqinStartupQueue removeObjectAtIndex:0];
            WuqinStartupNow = [item[@"at"] doubleValue];
            if (WuqinStartupNow != times[WuqinStartupPumped])
                fprintf(stderr, "mode=%s attempt=%u expected=%.9f actual=%.9f\n", mode.UTF8String,
                        WuqinStartupPumped + 1, times[WuqinStartupPumped], WuqinStartupNow);
            WuqinStartupCheck(WuqinStartupNow == times[WuqinStartupPumped], "preserve absolute deadlines");
            WuqinStartupPumped++;
            dispatch_block_t block = item[@"block"]; block();
        }
        WuqinStartupCheck(WuqinStartupPumped == attempts && WuqinStartupEnqueued == attempts, "stop immediately on success or fifth failure");
        WuqinStartupCheck(wuqin_shellxhellobridge_startupReady(&WuqinShellXHelloBridgeStartup,
            WuqinShellXHelloBridgeStartup.required) == complete, "completion reflects every required component");
        WuqinStartupCheck(WuqinStartupNotifies == 0, "registration never posts screenshot request");
        WuqinStartupCheck(WuqinStartupItems.firstObject == builtin &&
            [[builtin pluginIdentifier] isEqual:@"translate"], "built-in translation untouched");
        BOOL springboard = [WuqinStartupHost isEqual:@"com.apple.springboard"];
        BOOL prefs = [WuqinStartupHost isEqual:@"com.apple.Preferences"];
        WuqinStartupCheck(WuqinStartupCommandCalls == (prefs ? 1u : 0u), "finished settings command is not retried");
        WuqinStartupCheck(WuqinStartupNamesCalls == (prefs ? attempts : 0u), "unfinished names remain independent");
        WuqinStartupCheck(WuqinStartupMenuCalls == (springboard ? ([mode isEqual:@"menu-late"] ? attempts : 1u) : 0u), "finished menu is not retried");
        WuqinStartupCheck(WuqinStartupURLCalls == (springboard ? ([mode isEqual:@"url-late"] ? attempts : 1u) : 0u), "finished URL routing is not retried");
        BOOL hasNative = springboard && ![mode isEqual:@"manager-missing"] && !WuqinStartupBadCollection;
        BOOL existing = [mode isEqual:@"already-present"] || [mode hasPrefix:@"existing-"];
        BOOL fourthIncomplete = [mode isEqual:@"never-auth"] || [mode isEqual:@"existing-never-auth"] ||
                                [mode isEqual:@"existing-foreign"];
        for (unsigned slot = 0; slot < 4; slot++) {
            unsigned expected = hasNative && !existing ? 1u : 0u;
            if (!existing && slot == 3 && WuqinStartupFourthAt > 0) expected = attempts;
            WuqinStartupCheck(WuqinStartupCreated[slot] == expected, "only unfinished image slots are reconstructed");
            unsigned registered = hasNative && !existing && ![mode isEqual:@"never-auth"] ? 1u : 0u;
            if (slot < 3 && hasNative && !existing) registered = 1;
            WuqinStartupCheck(WuqinStartupRegistered[slot] == registered, "accepted actions register once and preserve authorization");
        }
        WuqinStartupCheck(WuqinStartupLauncherCount == (hasNative && !existing ? 1u : 0u), "launcher registered once independently");
        if ([mode isEqual:@"menu-late"] || [mode isEqual:@"url-late"])
            WuqinStartupCheck(WuqinStartupShared == 1, "no manager work solely to retry another module");
        WuqinStartupCheck(WuqinShellXHelloBridgeRetainedActions.count ==
            (hasNative ? (fourthIncomplete ? 3u : 4u) : 0u), "retain successfully accepted or validated existing native actions");
        printf("PASS host startup runtime %s: %u assertions (virtual clock/mock dependencies; not iOS/UI)\n",
               mode.UTF8String, WuqinStartupChecks);
    }
    return 0;
}
