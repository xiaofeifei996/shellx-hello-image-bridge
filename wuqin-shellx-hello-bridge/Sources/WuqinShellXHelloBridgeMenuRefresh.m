#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>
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

// SHELLX 11.3 resolves a plugin immediately before wiring that button.
// Match the lookup to its own target/action inside this window's reload only.
// Never zip two lists by position: the bars can be reordered independently.
typedef void (*WuqinMenuRefreshBindIMP)(id, SEL, id, SEL, UIControlEvents);
static WuqinMenuRefreshBindIMP WuqinMenuRefreshSquare, WuqinMenuRefreshIcon;
static id (*WuqinMenuRefreshLookup)(id, SEL, id);
static id WuqinMenuRefreshWindow;
static NSArray<NSDictionary *> *WuqinMenuRefreshBars;
static NSString *WuqinMenuRefreshRow;

static id wuqin_menurefresh_lookup(id self, SEL cmd, id row) {
    id plugin = WuqinMenuRefreshLookup(self, cmd, row);
    if ([NSThread isMainThread] && self == WuqinMenuRefreshWindow) {
        WuqinMenuRefreshRow = nil;
        if (plugin && [row isKindOfClass:NSString.class] &&
            (WuqinMenuRefreshBars.firstObject[row] || WuqinMenuRefreshBars.lastObject[row]))
            WuqinMenuRefreshRow = [row copy];
    }
    return plugin;
}

// Alpha fingerprints of the four known small text bitmaps (Hello 6.8.0-8).
// Keep the central 10x6 of a 16x16 high-quality alpha draw, not image files.
// Match the actual displayed artwork, never an action name or a fixed slot.
static const uint8_t WuqinMenuTextMasks[4][60] = {
    {
          4,  11,  12,  14,   3,   3,  11,   6,  12,   2,
         31,  54,  60,  67,  58,  56,  93,  83,  91,  25,
         58,  67,  65,  68,  59,  36,  87,  92,  65,   9,
         58,  70,  68,  70,  58,  48,  97,  89,  87,  22,
         58,  17,  17,  58,  53,  26,  97,  73,  90,   0,
          8,   1,   0,  19,   3,   4,  12,   9,  12,   0,
    },
    {
          9,  20,  18,  20,   8,   3,   5,   5,   9,   1,
         63,  97, 100,  86,  54,  71, 102,  66, 100,  36,
         65,  88, 115,  79,  52,  96, 137,  96,  88,  18,
         64,  66,  94,  54,  51,  86, 137, 109, 112,  25,
         69,  77,  91,  84,  65,  59,  90,  57,  81,  16,
         10,  12,   8,  11,  11,   3,  11,   0,   4,   0,
    },
    {
         17,  29,  20,   6,   2,   0,   7,  24,   4,   0,
         62, 106, 104,  85,  63,  69,  80,  98,  79,  61,
         45, 104,  70,  63,  53,  23,  43,  86,  74,  21,
         48, 107,  62,  98,  31,  42,  62, 115,  69,  35,
         56,  91, 102,  84,  55,   4,  19,  82,   7,   3,
          0,   1,  25,   3,  16,   0,  18,  29,   0,   0,
    },
    {
          1,   4,   0,   0,   0,   2,   2,   5,   4,   1,
         71, 114,  84, 100,  32,  51,  67, 108, 110,  21,
         99, 163, 112, 124,  54,  65,  61, 134, 123,  23,
        102, 143, 121, 130,  50,  68,  72, 128, 117,  29,
        108, 155, 108, 105,  41,  78,  79, 112,  94,  26,
         31,  40,  46,  46,  12,  20,   5,  16,   7,   0,
    },
};

static int wuqin_menurefresh_textMask(const uint8_t alpha[256]) {
    int outside = 0;
    for (int i = 0; i < 256; i++) {
        if (i / 16 < 5 || i / 16 > 10 || i % 16 < 3 || i % 16 > 12)
            outside += alpha[i];
    }
    if (outside > 96) return 0;
    // L1 error across the whole grid: allow resampling, reject unrelated ink.
    for (int k = 0; k < 4; k++) {
        int error = outside;
        for (int i = 0; i < 60; i++)
            error += abs(alpha[(5 + i / 10) * 16 + 3 + i % 10] - WuqinMenuTextMasks[k][i]);
        if (error <= 720) return 1;
    }
    return 0;
}

static void wuqin_menurefresh_textIcon(id button) {
    SEL getter = NSSelectorFromString(@"iconView");
    if (!wuqin_menurefresh_hasSignature(class_getInstanceMethod([button class], getter), "@", 2)) return;
    UIImageView *view = ((id (*)(id, SEL))objc_msgSend)(button, getter);
    if (![view isKindOfClass:UIImageView.class]) return;
    UIImage *image = view.image;
    if (![image isKindOfClass:UIImage.class] || [image isSymbolImage]) return;
    CGImageRef bitmap = image.CGImage;
    if (!bitmap) return;
    size_t width = CGImageGetWidth(bitmap);
    if (width < 16 || width > 512 || width != CGImageGetHeight(bitmap)) return;
    uint8_t alpha[256] = {0};
    CGContextRef ctx = CGBitmapContextCreate(alpha, 16, 16, 8, 16, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    if (!ctx) return;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, CGRectMake(0, 0, 16, 16), bitmap);
    CGContextRelease(ctx);
    if (!wuqin_menurefresh_textMask(alpha)) return;
    UIImage *star = [UIImage systemImageNamed:@"sparkles"];
    if (star && view.image == image) view.image = star;
}

static void wuqin_menurefresh_bind(WuqinMenuRefreshBindIMP original, id button, SEL cmd,
                                   id target, SEL action, UIControlEvents events) {
    NSDictionary *entry = nil;
    if ([NSThread isMainThread] && WuqinMenuRefreshRow && target == WuqinMenuRefreshWindow) {
        NSString *row = WuqinMenuRefreshRow;
        WuqinMenuRefreshRow = nil;
        if (events == UIControlEventTouchUpInside) {
            if (action == NSSelectorFromString(@"pluginInitBtnTapped:")) entry = WuqinMenuRefreshBars.firstObject[row];
            if (action == NSSelectorFromString(@"pluginActionBtnTapped:")) entry = WuqinMenuRefreshBars.lastObject[row];
        }
    }
    original(button, cmd, target, action, events);
    if (!entry) return;
    NSString *title = entry[@"title"];
    if (!title.length) return;
    id label = ((id (*)(id, SEL))objc_msgSend)(button, NSSelectorFromString(@"titleLabel"));
    if ([label isKindOfClass:UILabel.class]) ((UILabel *)label).text = title;
    if ([entry[@"checkIcon"] boolValue]) {
        @try { wuqin_menurefresh_textIcon(button); }
        @catch (__unused NSException *exception) { /* keep the native image */ }
    }
}

static void wuqin_menurefresh_square(id b, SEL c, id t, SEL a, UIControlEvents e) {
    wuqin_menurefresh_bind(WuqinMenuRefreshSquare, b, c, t, a, e);
}
static void wuqin_menurefresh_icon(id b, SEL c, id t, SEL a, UIControlEvents e) {
    wuqin_menurefresh_bind(WuqinMenuRefreshIcon, b, c, t, a, e);
}

static void wuqin_menurefresh_button(Class cls, IMP hook, WuqinMenuRefreshBindIMP *original) {
    if (!cls || *original || ![cls isSubclassOfClass:UIControl.class] || cls == UIControl.class) return;
    SEL bind = NSSelectorFromString(@"addTarget:action:forControlEvents:");
    Method method = class_getInstanceMethod(cls, bind);
    if (!wuqin_menurefresh_hasSignature(method, "v", 5) ||
        !wuqin_menurefresh_methodType(method, 2, "@") || !wuqin_menurefresh_methodType(method, 3, ":") ||
        !wuqin_menurefresh_methodType(method, 4, @encode(UIControlEvents)) ||
        !wuqin_menurefresh_hasSignature(class_getInstanceMethod(cls, NSSelectorFromString(@"titleLabel")), "@", 2)) return;
    MSHookMessageEx(cls, bind, hook, (IMP *)original);
}

static void wuqin_menurefresh_reloadPluginsUI(id self, SEL command) {
    wuqin_menurefresh_syncPluginMetadata();
    if (!WuqinOriginalReloadPluginsUI) return;
    if (![NSThread isMainThread] || !WuqinMenuRefreshLookup) {
        WuqinOriginalReloadPluginsUI(self, command);
        return;
    }
    id outerWindow = WuqinMenuRefreshWindow;
    NSArray *outerBars = WuqinMenuRefreshBars;
    NSString *outerRow = WuqinMenuRefreshRow;
    WuqinMenuRefreshWindow = self;
    WuqinMenuRefreshRow = nil;
    WuqinMenuRefreshBars = nil;
    @try {
        WuqinMenuRefreshBars = wuqin_shellxsettingsnames_bars();
    } @catch (__unused NSException *exception) { /* fall back to native titles */ }
    @try {
        WuqinOriginalReloadPluginsUI(self, command);
    } @finally {
        WuqinMenuRefreshWindow = outerWindow;
        WuqinMenuRefreshBars = outerBars;
        WuqinMenuRefreshRow = outerRow;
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
    if (WuqinMenuRefreshHookInstalled && WuqinMenuRefreshLookup &&
        WuqinMenuRefreshSquare && WuqinMenuRefreshIcon) return YES;
    Class cls = NSClassFromString(@"SSAreaCaptureWindow");
    SEL selector = NSSelectorFromString(@"reloadPluginsUI");
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!wuqin_menurefresh_hasSignature(method, "v", 2)) return NO;
    SEL lookup = NSSelectorFromString(@"pluginForId:");
    Method plugin = class_getInstanceMethod(cls, lookup);
    if (!WuqinMenuRefreshLookup && wuqin_menurefresh_hasSignature(plugin, "@", 3) &&
        wuqin_menurefresh_methodType(plugin, 2, "@")) {
        wuqin_menurefresh_button(NSClassFromString(@"SSSquareButton"), (IMP)wuqin_menurefresh_square, &WuqinMenuRefreshSquare);
        wuqin_menurefresh_button(NSClassFromString(@"SSMenuIconTextButton"), (IMP)wuqin_menurefresh_icon, &WuqinMenuRefreshIcon);
        if (WuqinMenuRefreshSquare && WuqinMenuRefreshIcon)
            MSHookMessageEx(cls, lookup, (IMP)wuqin_menurefresh_lookup, (IMP *)&WuqinMenuRefreshLookup);
    }
    if (!WuqinMenuRefreshHookInstalled) {
        MSHookMessageEx(cls, selector, (IMP)wuqin_menurefresh_reloadPluginsUI,
                        (IMP *)&WuqinOriginalReloadPluginsUI);
        WuqinMenuRefreshHookInstalled = WuqinOriginalReloadPluginsUI != NULL;
    }
    return WuqinMenuRefreshHookInstalled && WuqinMenuRefreshLookup &&
        WuqinMenuRefreshSquare && WuqinMenuRefreshIcon;
}

BOOL wuqin_shellxhellobridge_installPluginNameRefresh(void) {
    if (![NSThread isMainThread] || !wuqin_menurefresh_isSpringBoard()) return NO;
    wuqin_menurefresh_registerMetadataRequests();
    BOOL ready = wuqin_menurefresh_tryInstall() && WuqinMetadataRequestRegistered;
    if (ready) {
        if (WuqinMenuRefreshBundleObserver) {
            [[NSNotificationCenter defaultCenter] removeObserver:WuqinMenuRefreshBundleObserver];
            WuqinMenuRefreshBundleObserver = nil;
        }
        return WuqinMetadataRequestRegistered;
    }
    if (!WuqinMenuRefreshBundleObserver) {
        WuqinMenuRefreshBundleObserver =
            [[NSNotificationCenter defaultCenter]
                addObserverForName:NSBundleDidLoadNotification
                            object:nil
                             queue:[NSOperationQueue mainQueue]
                        usingBlock:^(__unused NSNotification *notification) {
            (void)wuqin_shellxhellobridge_installPluginNameRefresh();
        }];
    }
    return NO;
}
