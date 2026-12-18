#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>
#include <notify.h>

// SHELLX 11.3's existing selectors: do not emit a replacement Snapper3Plugin protocol.
@protocol AxsShellXHelloLauncherManager <NSObject>
+ (instancetype)sharedInstance;
- (void)registerPlugin:(id)plugin;
- (id)plugins;
@end

static NSString * const AxsShellXHelloLauncherIdentifier = @"com.axs.shellxhellolauncher.open";
static BOOL AxsShellXHelloLauncherRegistered;
static BOOL AxsShellXHelloLauncherPending;
static NSTimeInterval AxsShellXHelloLauncherLastTap = -1000;
static NSUInteger AxsShellXHelloLauncherRequestCount;
static id AxsShellXHelloLauncherRetainedPlugin;

static BOOL axs_shellxhellolauncher_available(void) {
    // Presence/ABI check only; no call into Hello, no authorization/state override.
    Class cls = NSClassFromString(@"JRCTXM");
    Method m = cls ? class_getClassMethod(cls, NSSelectorFromString(@"UEPXOD:")) : NULL;
    if (!m || method_getNumberOfArguments(m) != 3) return NO;
    char type[8] = {0};
    method_getReturnType(m, type, sizeof(type));
    if (type[0] != 'v') return NO;
    method_getArgumentType(m, 2, type, sizeof(type));
    return type[0] == '@';
}

static void axs_shellxhellolauncher_request(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ axs_shellxhellolauncher_request(); });
        return;
    }
    if (!axs_shellxhellolauncher_available()) {
        NSLog(@"[AxsShellXHelloLauncher] Hello interface unavailable; request not sent");
        return;
    }
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (AxsShellXHelloLauncherPending || now - AxsShellXHelloLauncherLastTap < 0.0) return;
    AxsShellXHelloLauncherPending = YES;
    AxsShellXHelloLauncherLastTap = now;
    NSUInteger request = ++AxsShellXHelloLauncherRequestCount;
    // SHELLX owns native teardown (removeSnapAfterProcessing=YES); completion is not awaited.
    // 0.1.3 trial: no fixed wait; keep main-queue asynchronous handoff, not inline delivery.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        // Exactly ONE native notification for this accepted click. No retries or fallback.
        uint32_t status = notify_post("cn.zqbb.hello.keyboard.ai.screenshot.notif");
        AxsShellXHelloLauncherPending = NO;
        NSLog(@"[AxsShellXHelloLauncher] request=%lu notify_status=%u (not a UI result)",
              (unsigned long)request, status);
    });
}

@interface AxsShellXHelloLauncherPlugin : NSObject
@end

@implementation AxsShellXHelloLauncherPlugin
- (BOOL)removeSnapAfterProcessing { return YES; }
- (UIImage *)image { return [UIImage systemImageNamed:@"viewfinder"]; }
- (UIImage *)imageForMenuAndSettings { return [self image]; }
- (NSString *)pluginIdentifier { return AxsShellXHelloLauncherIdentifier; }
- (BOOL)shouldRegister { return axs_shellxhellolauncher_available(); }
- (BOOL)showInSettings { return YES; }
- (BOOL)disabledInitially { return NO; }
- (NSString *)name { return @"Hello 截图入口"; }
- (NSString *)info { return @"关闭 SHELLX 后请求 Hello 自有截图界面（测试入口）"; }
- (NSString *)tweakIdentifier { return @"com.axs.shellxhellolauncher"; }
- (NSString *)email { return @""; }
- (NSString *)twitter { return @""; }
- (NSString *)website { return @""; }
- (NSString *)developer { return @"xiaofeifei996"; }
- (BOOL)isBottomPlugin { return YES; }
- (void)bottomPluginActionTapped { axs_shellxhellolauncher_request(); }
// Intentionally no processImage: or internal_doActionBarAction: selector.
// Those have other dispatch semantics and would override the no-argument action.
@end

static BOOL axs_shellxhellolauncher_contains(id collection) {
    NSArray *values;
    if ([collection isKindOfClass:NSArray.class]) values = collection;
    else if ([collection isKindOfClass:NSDictionary.class]) values = [collection allValues];
    else if ([collection isKindOfClass:NSSet.class]) values = [collection allObjects];
    else return NO;
    for (id plugin in values) {
        if (![plugin respondsToSelector:@selector(pluginIdentifier)]) continue;
        id identifier = [plugin pluginIdentifier];
        if ([identifier isKindOfClass:NSString.class] &&
            [identifier isEqualToString:AxsShellXHelloLauncherIdentifier]) return YES;
    }
    return NO;
}

static void axs_shellxhellolauncher_register(void) {
    if (AxsShellXHelloLauncherRegistered || !axs_shellxhellolauncher_available()) return;
    Class cls = NSClassFromString(@"SHELLXPluginManager");
    Method shared = cls ? class_getClassMethod(cls, @selector(sharedInstance)) : NULL;
    if (!shared || method_getNumberOfArguments(shared) != 2 ||
        !class_getInstanceMethod(cls, @selector(registerPlugin:)) ||
        !class_getInstanceMethod(cls, @selector(plugins))) return;
    @try {
        id<AxsShellXHelloLauncherManager> manager =
            [(Class<AxsShellXHelloLauncherManager>)cls sharedInstance];
        if (!manager) return;
        id collection = [manager plugins];
        if (![collection isKindOfClass:NSArray.class] &&
            ![collection isKindOfClass:NSDictionary.class] &&
            ![collection isKindOfClass:NSSet.class]) return;
        if (axs_shellxhellolauncher_contains(collection)) {
            AxsShellXHelloLauncherRegistered = YES;
            return;
        }
        AxsShellXHelloLauncherPlugin *plugin = [AxsShellXHelloLauncherPlugin new];
        if (![plugin shouldRegister]) return;
        [manager registerPlugin:plugin];
        if (axs_shellxhellolauncher_contains([manager plugins])) {
            AxsShellXHelloLauncherRetainedPlugin = plugin;
            AxsShellXHelloLauncherRegistered = YES;
            NSLog(@"[AxsShellXHelloLauncher] independent menu entry registered");
        }
    } @catch (NSException *exception) {
        NSLog(@"[AxsShellXHelloLauncher] registration stopped (%@)", exception.name);
    }
}

__attribute__((constructor)) static void axs_shellxhellolauncher_initialize(void) {
    @autoreleasepool {
        const NSTimeInterval delays[] = {0, 2, 5, 12, 30};
        for (NSUInteger i = 0; i < sizeof(delays) / sizeof(delays[0]); i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ axs_shellxhellolauncher_register(); });
        }
    }
}
