#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <substrate.h>
#include "WuqinShellXHelloBridgeURLMatch.h"
#include <stdlib.h>

// Hook only SpringBoard's legacy URL dispatch chain. No UIApplication-wide
// interception, openSensitiveURL, unlock requests, settings writes or new app.
static void (*WuqinShellXHelloBridgeURLRequest)(void);
static BOOL WuqinShellXHelloBridgeURLSingleInstalled;
static BOOL WuqinShellXHelloBridgeURLPublicInstalled;
static BOOL (*WuqinShellXHelloBridgeURLSingleBoolOriginal)(id, SEL, id);
static void (*WuqinShellXHelloBridgeURLSingleVoidOriginal)(id, SEL, id);
static BOOL (*WuqinShellXHelloBridgeURLPublicBoolOriginal)(id, SEL, id, BOOL);
static void (*WuqinShellXHelloBridgeURLPublicVoidOriginal)(id, SEL, id, BOOL);

static BOOL wuqin_shellxhellobridge_routeURL(id value) {
    if (!WuqinShellXHelloBridgeURLRequest ||
        ![value isKindOfClass:[NSURL class]]) return NO;
    NSString *text = [(NSURL *)value absoluteString];
    if (!text) return NO;
    NSData *encoded = [text dataUsingEncoding:NSUTF8StringEncoding
                           allowLossyConversion:NO];
    if (!encoded || encoded.length != [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding] ||
        !wuqin_shellxhellobridge_matchesURLString(encoded.bytes, encoded.length)) return NO;
    // The shared launcher owns main-queue delivery and the pending guard.
    // Handling this URL means request accepted, never that Hello UI appeared.
    WuqinShellXHelloBridgeURLRequest();
    return YES;
}

static BOOL wuqin_shellxhellobridge_URLSingleBool(id self, SEL command, id url) {
    if (wuqin_shellxhellobridge_routeURL(url)) return YES;
    return WuqinShellXHelloBridgeURLSingleBoolOriginal
        ? WuqinShellXHelloBridgeURLSingleBoolOriginal(self, command, url) : NO;
}

static void wuqin_shellxhellobridge_URLSingleVoid(id self, SEL command, id url) {
    if (wuqin_shellxhellobridge_routeURL(url)) return;
    if (WuqinShellXHelloBridgeURLSingleVoidOriginal)
        WuqinShellXHelloBridgeURLSingleVoidOriginal(self, command, url);
}

static BOOL wuqin_shellxhellobridge_URLPublicBool(id self, SEL command, id url,
                                                BOOL publicURLsOnly) {
    if (wuqin_shellxhellobridge_routeURL(url)) return YES;
    return WuqinShellXHelloBridgeURLPublicBoolOriginal
        ? WuqinShellXHelloBridgeURLPublicBoolOriginal(self, command, url, publicURLsOnly) : NO;
}

static void wuqin_shellxhellobridge_URLPublicVoid(id self, SEL command, id url,
                                                BOOL publicURLsOnly) {
    if (wuqin_shellxhellobridge_routeURL(url)) return;
    if (WuqinShellXHelloBridgeURLPublicVoidOriginal)
        WuqinShellXHelloBridgeURLPublicVoidOriginal(self, command, url, publicURLsOnly);
}

static char wuqin_shellxhellobridge_URLSignature(Class cls, SEL selector,
                                                BOOL hasPublicFlag) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != (hasPublicFlag ? 4u : 3u))
        return 0;
    char *urlType = method_copyArgumentType(method, 2);
    BOOL valid = urlType && strcmp(urlType, "@") == 0;
    free(urlType);
    if (hasPublicFlag) {
        char *flagType = method_copyArgumentType(method, 3);
        valid = valid && flagType && strcmp(flagType, "B") == 0;
        free(flagType);
    }
    char *result = method_copyReturnType(method);
    char kind = valid && result && (strcmp(result, "B") == 0 || strcmp(result, "v") == 0)
        ? result[0] : 0;
    free(result);
    return kind;
}

BOOL wuqin_shellxhellobridge_installURLRouting(void (*request)(void)) {
    if (!request) return NO;
    Class cls = NSClassFromString(@"SpringBoard");
    if (!cls) return NO;
    WuqinShellXHelloBridgeURLRequest = request;
    // Each selector has its own saved IMP, signature guard and once-only flag.
    // Supporting BOOL and void avoids assuming an ABI from a selector name.
    SEL publicSelector = NSSelectorFromString(@"applicationOpenURL:publicURLsOnly:");
    if (!WuqinShellXHelloBridgeURLPublicInstalled) {
        char kind = wuqin_shellxhellobridge_URLSignature(cls, publicSelector, YES);
        if (kind == 'B') {
            MSHookMessageEx(cls, publicSelector,
                (IMP)wuqin_shellxhellobridge_URLPublicBool,
                (IMP *)&WuqinShellXHelloBridgeURLPublicBoolOriginal);
        } else if (kind == 'v') {
            MSHookMessageEx(cls, publicSelector,
                (IMP)wuqin_shellxhellobridge_URLPublicVoid,
                (IMP *)&WuqinShellXHelloBridgeURLPublicVoidOriginal);
        }
        if (kind) WuqinShellXHelloBridgeURLPublicInstalled =
            WuqinShellXHelloBridgeURLPublicBoolOriginal || WuqinShellXHelloBridgeURLPublicVoidOriginal;
    }
    SEL singleSelector = NSSelectorFromString(@"applicationOpenURL:");
    if (!WuqinShellXHelloBridgeURLSingleInstalled) {
        char kind = wuqin_shellxhellobridge_URLSignature(cls, singleSelector, NO);
        if (kind == 'B') {
            MSHookMessageEx(cls, singleSelector,
                (IMP)wuqin_shellxhellobridge_URLSingleBool,
                (IMP *)&WuqinShellXHelloBridgeURLSingleBoolOriginal);
        } else if (kind == 'v') {
            MSHookMessageEx(cls, singleSelector,
                (IMP)wuqin_shellxhellobridge_URLSingleVoid,
                (IMP *)&WuqinShellXHelloBridgeURLSingleVoidOriginal);
        }
        if (kind) WuqinShellXHelloBridgeURLSingleInstalled =
            WuqinShellXHelloBridgeURLSingleBoolOriginal || WuqinShellXHelloBridgeURLSingleVoidOriginal;
    }
    return WuqinShellXHelloBridgeURLPublicInstalled && WuqinShellXHelloBridgeURLSingleInstalled;
}
