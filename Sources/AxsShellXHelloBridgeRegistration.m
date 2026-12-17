#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>
#include <string.h>
#include <stdlib.h>

// Private interfaces verified in Hello 6.8.0-8 and SHELLX 11.3 metadata.
// No replacement protocol named Snapper3Plugin is emitted into the process.
@protocol AxsShellXHelloBridgeNativePlugin <NSObject>
- (void)setMySnapperAction_:(int)action;
- (int)mySnapperAction_;
- (NSString *)pluginIdentifier;
- (void)processImage:(UIImage *)image;
- (BOOL)shouldRegister;
@end

@protocol AxsShellXHelloBridgeNativeManager <NSObject>
+ (instancetype)sharedInstance;
- (void)registerPlugin:(id)plugin;
- (id)plugins;
@end

static NSMutableSet<NSString *> *AxsShellXHelloBridgeRegisteredIDs;
static NSMutableArray *AxsShellXHelloBridgeRetainedPlugins;

static BOOL axs_shellxhellobridge_methodType(Class cls, SEL sel,
                                            unsigned int argument, const char *type) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return NO;
    char *actual = argument == 0 ? method_copyReturnType(method)
                                : method_copyArgumentType(method, argument);
    BOOL match = actual && strcmp(actual, type) == 0;
    free(actual);
    return match;
}

static BOOL axs_shellxhellobridge_nativeClassIsSupported(Class cls) {
    return cls &&
        axs_shellxhellobridge_methodType(cls, @selector(processImage:), 0, "v") &&
        axs_shellxhellobridge_methodType(cls, @selector(processImage:), 2, "@") &&
        axs_shellxhellobridge_methodType(cls, @selector(mySnapperAction_), 0, "i") &&
        axs_shellxhellobridge_methodType(cls, @selector(setMySnapperAction_:), 0, "v") &&
        axs_shellxhellobridge_methodType(cls, @selector(setMySnapperAction_:), 2, "i") &&
        axs_shellxhellobridge_methodType(cls, @selector(pluginIdentifier), 0, "@");
}

static NSSet<NSString *> *axs_shellxhellobridge_existingIDs(id collection) {
    NSArray *values = nil;
    if ([collection isKindOfClass:[NSDictionary class]]) {
        values = [collection allValues];
    } else if ([collection isKindOfClass:[NSArray class]]) {
        values = collection;
    } else if ([collection isKindOfClass:[NSSet class]]) {
        values = [collection allObjects];
    } else {
        return nil; // Unknown manager contract: do not risk duplicate registration.
    }
    NSMutableSet *ids = [NSMutableSet set];
    for (id plugin in values) {
        if (![plugin respondsToSelector:@selector(pluginIdentifier)]) continue;
        id identifier = [(id<AxsShellXHelloBridgeNativePlugin>)plugin pluginIdentifier];
        if ([identifier isKindOfClass:[NSString class]] && [identifier length]) {
            [ids addObject:identifier];
        }
    }
    return ids;
}

static void axs_shellxhellobridge_register(void) {
    NSCAssert([NSThread isMainThread], @"Registration must run on the main queue");
    Class helloClass = NSClassFromString(@"TBPJTG");
    Class managerClass = NSClassFromString(@"SHELLXPluginManager");
    if (!axs_shellxhellobridge_nativeClassIsSupported(helloClass) ||
        ![managerClass respondsToSelector:@selector(sharedInstance)]) return;
    @try {
        id<AxsShellXHelloBridgeNativeManager> manager =
            [(Class<AxsShellXHelloBridgeNativeManager>)managerClass sharedInstance];
        if (![manager respondsToSelector:@selector(registerPlugin:)] ||
            ![manager respondsToSelector:@selector(plugins)]) return;
        NSSet *existing = axs_shellxhellobridge_existingIDs([manager plugins]);
        if (!existing) return;
        NSMutableArray *candidates = [NSMutableArray array];
        NSMutableSet *candidateIDs = [NSMutableSet set];
        // Native action indices are verified by the static analysis evidence.
        for (int action = 1; action <= 4; action++) {
            id<AxsShellXHelloBridgeNativePlugin> plugin = [[helloClass alloc] init];
            [plugin setMySnapperAction_:action];
            if ([plugin mySnapperAction_] != action) return;
            NSString *identifier = [plugin pluginIdentifier];
            if (![identifier isKindOfClass:[NSString class]] || !identifier.length ||
                [candidateIDs containsObject:identifier]) return;
            [candidateIDs addObject:identifier];
            [candidates addObject:plugin];
        }
        if (!AxsShellXHelloBridgeRegisteredIDs) {
            AxsShellXHelloBridgeRegisteredIDs = [NSMutableSet set];
            AxsShellXHelloBridgeRetainedPlugins = [NSMutableArray array];
        }
        for (id<AxsShellXHelloBridgeNativePlugin> plugin in candidates) {
            NSString *identifier = [plugin pluginIdentifier];
            if ([existing containsObject:identifier] ||
                [AxsShellXHelloBridgeRegisteredIDs containsObject:identifier]) continue;
            // Respect Hello's registration/activation decision; never override it.
            if ([plugin respondsToSelector:@selector(shouldRegister)] &&
                ![plugin shouldRegister]) continue;
            [manager registerPlugin:plugin];
            NSSet *after = axs_shellxhellobridge_existingIDs([manager plugins]);
            if ([after containsObject:identifier]) {
                [AxsShellXHelloBridgeRegisteredIDs addObject:identifier];
                [AxsShellXHelloBridgeRetainedPlugins addObject:plugin];
                NSLog(@"[SHELLXHelloBridge] Registered native action %d", [plugin mySnapperAction_]);
            }
        }
    } @catch (NSException *exception) {
        // Do not log image data, preference contents, keys or native payloads.
        NSLog(@"[SHELLXHelloBridge] Registration stopped (%@)", exception.name);
    }
}

__attribute__((constructor)) static void axs_shellxhellobridge_initialize(void) {
    @autoreleasepool {
        // Bounded, main-queue attempts accommodate dylib initialization order.
        // Do not dlopen either product, hook their methods, or alter their files.
        const NSTimeInterval delays[] = {0, 2, 5, 12, 30};
        for (NSUInteger i = 0; i < sizeof(delays) / sizeof(delays[0]); i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                axs_shellxhellobridge_register();
            });
        }
    }
}
