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

static NSString *WuqinStartupHost, *WuqinStartupMode, *WuqinStartupProfile;
static dispatch_block_t WuqinStartupPending, WuqinStartupRequestPending;
static NSMutableArray *WuqinStartupItems, *WuqinStartupNativeLookups;
static unsigned WuqinStartupCreated[2][4], WuqinStartupAuthorized[2][4], WuqinStartupSubmitted[2][4];
static unsigned WuqinStartupAllocations[2];
static unsigned WuqinStartupChecks, WuqinStartupEnqueued, WuqinStartupAfterCount;
static unsigned WuqinStartupShared, WuqinStartupLauncherCount, WuqinStartupNotifies;
static unsigned WuqinStartupMenuCalls, WuqinStartupURLCalls, WuqinStartupCommandCalls, WuqinStartupNamesCalls;
static BOOL WuqinStartupDenied[2][4], WuqinStartupNativePresent[2], WuqinStartupNativeSupported[2];
static BOOL WuqinStartupLauncherReady, WuqinStartupRequestPhase;
static Class WuqinStartupLaunchers[2];

static void WuqinStartupCheck(BOOL ok, const char *label) {
    if (!ok) { fprintf(stderr, "FAIL startup [%s/%s]: %s\n",
                       WuqinStartupMode.UTF8String, WuqinStartupProfile.UTF8String, label); exit(1); }
    WuqinStartupChecks++;
}
@class WuqinStartupOldNative, WuqinStartupNewNative;
@interface WuqinStartupNative : NSObject
@property(nonatomic) int slot;
@end
// Old and new MUST remain unrelated siblings, not aliases or subclasses of
// each other: otherwise an isKindOfClass: bug could pass existing-object tests.
@interface WuqinStartupOldNative : WuqinStartupNative @end
@interface WuqinStartupNewNative : WuqinStartupNative @end
@implementation WuqinStartupOldNative @end
@implementation WuqinStartupNewNative @end
static unsigned WuqinStartupFlavor(Class cls) {
    WuqinStartupCheck(cls == WuqinStartupOldNative.class || cls == WuqinStartupNewNative.class,
                      "only explicit native fake classes constructed");
    return cls == WuqinStartupOldNative.class ? 0u : 1u;
}
@implementation WuqinStartupNative
+ (instancetype)allocWithZone:(NSZone *)zone {
    WuqinStartupAllocations[WuqinStartupFlavor(self)]++;
    return [super allocWithZone:zone];
}
- (void)setMySnapperAction_:(int)value {
    self.slot = value; WuqinStartupCreated[WuqinStartupFlavor(self.class)][value - 1]++;
}
- (int)mySnapperAction_ { return self.slot; }
- (NSString *)pluginIdentifier { return [NSString stringWithFormat:@"cn.zqbb.snapper3.plugin.ai.action.%d", self.slot]; }
- (BOOL)shouldRegister {
    unsigned flavor = WuqinStartupFlavor(self.class);
    WuqinStartupAuthorized[flavor][self.slot - 1]++;
    return !WuqinStartupDenied[flavor][self.slot - 1];
}
- (void)processImage:(UIImage *)image { (void)image; WuqinStartupCheck(NO, "must never process an image"); }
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
        WuqinStartupSubmitted[WuqinStartupFlavor([plugin class])][slot - 1]++;
        if (slot == 2 && [WuqinStartupMode isEqual:@"manager-reject"]) return;
    } else WuqinStartupLauncherCount++;
    [WuqinStartupItems addObject:plugin];
}
@end
// These IMPs are metadata-only canaries: no private screenshot/image method
// may run, including when its deliberately malformed encoding is probed.
static void WuqinStartupForbidden(id receiver, SEL selector, id value) {
    (void)receiver; (void)selector; (void)value;
    WuqinStartupCheck(NO, "private screenshot/image IMP must never be called");
}
static Class WuqinStartupMakeLauncher(const char *name, const char *selector,
                                      const char *types, BOOL instanceOnly) {
    Class cls = objc_allocateClassPair(NSObject.class, name, 0);
    WuqinStartupCheck(cls != Nil, "allocate launcher metadata fake");
    Class target = instanceOnly ? cls : object_getClass(cls);
    WuqinStartupCheck(class_addMethod(target, sel_registerName(selector),
                                     (IMP)WuqinStartupForbidden, types), "install launcher canary");
    objc_registerClassPair(cls);
    return cls;
}
static void WuqinStartupConfigure(void) {
    NSString *profile = WuqinStartupProfile;
    BOOL old = [profile isEqual:@"old"] || [profile isEqual:@"both"] ||
        [profile isEqual:@"bad-old"] || [profile isEqual:@"native-both-bad"] ||
        [profile isEqual:@"launcher-none"] || [profile isEqual:@"launcher-crossed"] ||
        [profile hasPrefix:@"launcher-old-"];
    BOOL new = [profile isEqual:@"new"] || [profile isEqual:@"both"] ||
        [profile isEqual:@"bad-old"] || [profile hasPrefix:@"native-"] ||
        [profile isEqual:@"launcher-none"] || [profile isEqual:@"launcher-crossed"] ||
        [profile hasPrefix:@"launcher-new-"];
    WuqinStartupCheck(old || new, "known compatibility profile");
    WuqinStartupNativePresent[0] = old && ![profile isEqual:@"native-none"];
    WuqinStartupNativePresent[1] = new && ![profile isEqual:@"native-none"];
    WuqinStartupNativeSupported[0] = WuqinStartupNativePresent[0] &&
        ![profile isEqual:@"bad-old"] && ![profile isEqual:@"native-both-bad"];
    WuqinStartupNativeSupported[1] = WuqinStartupNativePresent[1] &&
        ![profile isEqual:@"native-bad-new"] && ![profile isEqual:@"native-both-bad"];
    Class natives[] = {WuqinStartupOldNative.class, WuqinStartupNewNative.class};
    for (unsigned flavor = 0; flavor < 2; flavor++) {
        if (WuqinStartupNativePresent[flavor] && !WuqinStartupNativeSupported[flavor])
            WuqinStartupCheck(class_addMethod(natives[flavor], @selector(processImage:),
                (IMP)WuqinStartupForbidden, "i@:@"), "install incompatible native ABI");
        if (!(flavor == 0 ? old : new) || [profile isEqual:@"launcher-none"]) continue;
        const char *types = "v@:@";
        if ([profile hasSuffix:@"-return"] || (flavor == 0 && [profile isEqual:@"bad-old"])) types = "i@:@";
        if ([profile hasSuffix:@"-argument"]) types = "v@:i";
        if ([profile hasSuffix:@"-arity-short"]) types = "v@:";
        if ([profile hasSuffix:@"-arity-extra"]) types = "v@:@@";
        BOOL crossed = [profile isEqual:@"launcher-crossed"] || [profile hasSuffix:@"-crossed"];
        const char *selector = (flavor == 0) != crossed ? "UEPXOD:" : "GHXOAG:";
        WuqinStartupLaunchers[flavor] = WuqinStartupMakeLauncher(
            flavor == 0 ? "WuqinStartupOldLauncher" : "WuqinStartupNewLauncher",
            selector, types, [profile hasSuffix:@"-instance"]);
    }
    WuqinStartupLauncherReady = ![profile hasPrefix:@"launcher-"];
}
@implementation UIImage
+ (UIImage *)systemImageNamed:(NSString *)name { (void)name; return [self new]; }
@end

static Class WuqinStartupResolve(NSString *name) {
    if ([name isEqual:@"SHELLXPluginManager"]) return [WuqinStartupMode isEqual:@"manager-missing"] ? Nil : WuqinStartupManager.class;
    if ([name isEqual:@"TBPJTG"] || [name isEqual:@"NYIBQT"]) {
        [WuqinStartupNativeLookups addObject:name];
        unsigned flavor = [name isEqual:@"TBPJTG"] ? 0u : 1u;
        if ([WuqinStartupMode isEqual:@"native-missing"] || !WuqinStartupNativePresent[flavor]) return Nil;
        return flavor == 0 ? WuqinStartupOldNative.class : WuqinStartupNewNative.class;
    }
    if ([name isEqual:@"JRCTXM"] || [name isEqual:@"TOOMZY"])
        return [WuqinStartupMode isEqual:@"launcher-missing"] ? Nil : WuqinStartupLaunchers[[name isEqual:@"JRCTXM"] ? 0 : 1];
    WuqinStartupCheck(NO, "only explicitly supported class names may be looked up");
    return Nil;
}
static void WuqinStartupAsync(dispatch_queue_t queue, dispatch_block_t block) {
    WuqinStartupCheck(queue == dispatch_get_main_queue(), "main queue only");
    WuqinStartupCheck(!WuqinStartupRequestPhase, "main-thread screenshot request needs no extra async job");
    WuqinStartupCheck(WuqinStartupEnqueued == 0, "no additional startup work");
    WuqinStartupPending = [block copy];
    WuqinStartupEnqueued++;
}
static dispatch_time_t WuqinStartupTime(dispatch_time_t when, int64_t delta) {
    WuqinStartupCheck(WuqinStartupRequestPhase, "startup never computes a delayed deadline");
    WuqinStartupCheck(when == DISPATCH_TIME_NOW && delta == 0, "screenshot handoff is exactly 0ms");
    return DISPATCH_TIME_NOW;
}
static void WuqinStartupAfter(dispatch_time_t when, dispatch_queue_t queue, dispatch_block_t block) {
    WuqinStartupCheck(WuqinStartupRequestPhase, "startup must never schedule a delayed callback");
    WuqinStartupCheck(when == DISPATCH_TIME_NOW && queue == dispatch_get_main_queue(), "0ms main-queue handoff");
    WuqinStartupCheck(!WuqinStartupRequestPending && block != nil, "only one pending screenshot callback");
    WuqinStartupRequestPending = [block copy];
    WuqinStartupAfterCount++;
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
#define dispatch_time WuqinStartupTime
#include "../Sources/WuqinShellXHelloBridge.m"
#undef NSBundle
#undef NSClassFromString
#undef dispatch_async
#undef dispatch_after
#undef dispatch_time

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
uint32_t notify_post(const char *name) {
    WuqinStartupCheck(WuqinStartupRequestPhase, "no screenshot notification during startup");
    WuqinStartupCheck(name && strcmp(name, "cn.zqbb.hello.keyboard.ai.screenshot.notif") == 0,
                      "keep the original screenshot Darwin notification");
    WuqinStartupNotifies++;
    return NOTIFY_STATUS_OK;
}

static void WuqinStartupExerciseRequest(BOOL available) {
    WuqinStartupRequestPhase = YES;
    WuqinStartupCheck([NSThread isMainThread], "host request test runs on main thread");
    WuqinShellXHelloBridgeLauncherPlugin *launcher = [WuqinShellXHelloBridgeLauncherPlugin new];
    WuqinStartupCheck(![launcher respondsToSelector:@selector(processImage:)], "launcher never processes images");
    WuqinStartupCheck([launcher shouldRegister] == available, "launcher availability matches paired ABI");
    // Exercise both real public entry paths. Pending requests must merge before
    // the captured dispatch_after block runs, not synchronously post a notice.
    [launcher bottomPluginActionTapped];
    wuqin_shellxhellobridge_requestScreenshotUI();
    [launcher bottomPluginActionTapped];
    WuqinStartupCheck(WuqinStartupNotifies == 0, "request is asynchronous");
    WuqinStartupCheck(WuqinStartupAfterCount == (available ? 1u : 0u), "pending taps merge into one 0ms callback");
    WuqinStartupCheck(WuqinShellXHelloBridgeLauncherPending == available, "pending flag tracks the queued request");
    WuqinStartupCheck(WuqinShellXHelloBridgeRequestCount == (available ? 1u : 0u), "one request identifier for merged taps");
    if (available) {
        dispatch_block_t block = WuqinStartupRequestPending;
        WuqinStartupRequestPending = nil;
        WuqinStartupCheck(block != nil, "capture real notification callback");
        block();
        WuqinStartupCheck(WuqinStartupNotifies == 1, "exactly one original notification per merged request");
        WuqinStartupCheck(!WuqinShellXHelloBridgeLauncherPending, "notification clears pending state");
        // No cooldown is allowed: another tap immediately after completion is
        // another 0ms request, with the same original Darwin notification.
        [launcher bottomPluginActionTapped];
        WuqinStartupCheck(WuqinStartupAfterCount == 2 && WuqinStartupNotifies == 1,
                          "completed request permits immediate next asynchronous tap");
        block = WuqinStartupRequestPending;
        WuqinStartupRequestPending = nil;
        WuqinStartupCheck(block != nil, "capture second real notification callback");
        block();
        WuqinStartupCheck(WuqinStartupNotifies == 2 && WuqinShellXHelloBridgeRequestCount == 2,
                          "second completed request posts exactly once");
    }
    WuqinStartupCheck(!WuqinStartupRequestPending && !WuqinShellXHelloBridgeLauncherPending,
                      "request leaves no pending callback");
}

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
        WuqinStartupProfile = argc > 2 ? @(argv[2]) : @"old";
        NSString *provenance = argc > 3 ? @(argv[3]) : @"mixed";
        WuqinStartupCheck([@[@"mixed", @"old", @"new"] containsObject:provenance], "known existing-object provenance");
        WuqinStartupConfigure();
        WuqinStartupCheck(![WuqinStartupOldNative isSubclassOfClass:WuqinStartupNewNative.class] &&
                          ![WuqinStartupNewNative isSubclassOfClass:WuqinStartupOldNative.class], "native fakes are siblings");
        int selected = WuqinStartupNativeSupported[0] ? 0 : (WuqinStartupNativeSupported[1] ? 1 : -1);
        if ([mode isEqual:@"native-missing"]) selected = -1;
        Class expectedClass = selected < 0 ? Nil : (selected == 0 ? WuqinStartupOldNative.class : WuqinStartupNewNative.class);
        WuqinStartupNativeLookups = [NSMutableArray array];
        WuqinStartupCheck(wuqin_shellxhellobridge_nativeClassForPlugin(nil) == expectedClass,
                          "old ABI wins when supported, otherwise new ABI, otherwise closed");
        NSArray *expectedLookups = selected == 0 ? @[@"TBPJTG"] : @[@"TBPJTG", @"NYIBQT"];
        WuqinStartupCheck([WuqinStartupNativeLookups isEqual:expectedLookups], "explicit old-first native lookup order");
        WuqinStartupNativeLookups = nil;
        BOOL launcherReady = WuqinStartupLauncherReady && ![mode isEqual:@"launcher-missing"];
        WuqinStartupCheck(wuqin_shellxhellobridge_launcherAvailable() == launcherReady,
                          "paired launcher class/selector and complete ABI required");
        BOOL prefs = [mode hasPrefix:@"preferences"];
        BOOL springboard = !prefs && ![mode isEqual:@"other-host"];
        WuqinStartupHost = prefs ? @"com.apple.Preferences" : (springboard ? @"com.apple.springboard" : @"com.example.other");
        WuqinStartupItems = [NSMutableArray array];
        id builtin = [WuqinStartupBuiltin new];
        [WuqinStartupItems addObject:builtin];
        BOOL existing = [mode isEqual:@"already-present"] || [mode hasPrefix:@"existing-"];
        unsigned owners[4];
        for (unsigned slot = 0; slot < 4; slot++) {
            unsigned owner = selected == 0 ? 0u : 1u;
            if (existing && [WuqinStartupProfile isEqual:@"both"])
                owner = [provenance isEqual:@"old"] ? 0u : ([provenance isEqual:@"new"] ? 1u : slot % 2);
            owners[slot] = owner;
            // In both/deny modes the non-selected NEW class remains authorized.
            // A retry on a different version would therefore be observable.
            WuqinStartupDenied[owner][slot] = [mode isEqual:@"deny-all"] ||
                [mode isEqual:[NSString stringWithFormat:@"deny-%u", slot + 1]] ||
                (slot == 3 && [mode isEqual:@"existing-denied"]);
            if (!existing) continue;
            if (slot == 3 && [mode isEqual:@"existing-foreign"]) {
                [WuqinStartupItems addObject:[WuqinStartupForeign new]]; continue;
            }
            Class cls = owner == 0 ? WuqinStartupOldNative.class : WuqinStartupNewNative.class;
            WuqinStartupNative *native = [cls new];
            [native setMySnapperAction_:(int)slot + 1];
            [WuqinStartupItems addObject:native];
        }
        if (existing) [WuqinStartupItems addObject:[WuqinShellXHelloBridgeLauncherPlugin new]];
        memset(WuqinStartupCreated, 0, sizeof(WuqinStartupCreated));
        memset(WuqinStartupAllocations, 0, sizeof(WuqinStartupAllocations));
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
        BOOL nativeReady = usable && selected >= 0;
        unsigned expectedRetained = 0;
        for (unsigned slot = 0; slot < 4; slot++) {
            BOOL candidate = nativeReady && !existing;
            BOOL validType = nativeReady && WuqinStartupNativeSupported[owners[slot]] &&
                !(slot == 3 && [mode isEqual:@"existing-foreign"]);
            BOOL allowed = validType && !WuqinStartupDenied[owners[slot]][slot];
            BOOL accepted = allowed && !(slot == 1 && [mode isEqual:@"manager-reject"]);
            for (unsigned flavor = 0; flavor < 2; flavor++) {
                BOOL owner = flavor == owners[slot];
                WuqinStartupCheck(WuqinStartupCreated[flavor][slot] == (candidate && owner ? 1u : 0u),
                                  "one candidate of selected version; never fallback for authorization");
                WuqinStartupCheck(WuqinStartupAuthorized[flavor][slot] == (validType && owner ? 1u : 0u),
                                  "only actual native owner authorized once");
                WuqinStartupCheck(WuqinStartupSubmitted[flavor][slot] == (candidate && allowed && owner ? 1u : 0u),
                                  "one authorized submission; no alternate-version retry");
            }
            if (accepted) expectedRetained++;
            if (existing && accepted)
                WuqinStartupCheck([WuqinShellXHelloBridgeRetainedActions indexOfObjectIdenticalTo:WuqinStartupItems[slot + 1]] != NSNotFound,
                                  "keep exact original old/new native object without replacement");
        }
        for (unsigned flavor = 0; flavor < 2; flavor++)
            WuqinStartupCheck(WuqinStartupAllocations[flavor] ==
                (nativeReady && !existing && (int)flavor == selected ? 4u : 0u),
                "no hidden construction or allocation of fallback candidates");
        BOOL launcher = usable && !existing && launcherReady;
        WuqinStartupCheck(WuqinStartupLauncherCount == (launcher ? 1u : 0u), "independent launcher registration");
        WuqinStartupCheck((WuqinShellXHelloBridgeRetainedLauncher != nil) == launcher, "only retain a new accepted launcher");
        WuqinStartupCheck(WuqinShellXHelloBridgeRetainedActions.count == expectedRetained, "only retain accepted actions");
        WuqinStartupCheck(!WuqinStartupAfterCount && !WuqinStartupRequestPending &&
                          !WuqinShellXHelloBridgeLauncherPending && !WuqinShellXHelloBridgeRequestCount,
                          "startup has no delay, screenshot callback or request state");
        if ([mode isEqual:@"request"]) {
            WuqinStartupExerciseRequest(launcherReady);
            WuqinStartupCheck(WuqinStartupEnqueued == jobs && !WuqinStartupPending,
                              "requests do not restart registration");
            WuqinStartupCheck(WuqinStartupItems.firstObject == builtin && [[builtin pluginIdentifier] isEqual:@"translate"],
                              "screenshot requests leave built-in translation untouched");
        }
        printf("PASS host startup runtime %s/%s/%s: %u assertions (single pass/mock dependencies; not iOS/UI)\n",
               mode.UTF8String, WuqinStartupProfile.UTF8String, provenance.UTF8String, WuqinStartupChecks);
    }
    return 0;
}
