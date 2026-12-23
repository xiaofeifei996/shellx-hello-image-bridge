#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern BOOL wuqin_shellxhellobridge_installURLRouting(void (*request)(void));
static unsigned WuqinURLTestPassed, WuqinURLTestHooks, WuqinURLTestRequests;
static unsigned WuqinURLTestSingle, WuqinURLTestPublic;
static BOOL WuqinURLTestSingleVoid, WuqinURLTestPublicVoid, WuqinURLTestNested;
static id WuqinURLTestLastSelf, WuqinURLTestLastURL;
static SEL WuqinURLTestLastSelector;
static BOOL WuqinURLTestLastFlag;

static void WuqinURLTestCheck(BOOL condition, const char *label) {
    if (!condition) { fprintf(stderr, "FAIL %s\n", label); exit(1); }
    WuqinURLTestPassed++;
}
static void WuqinURLTestRequest(void) { WuqinURLTestRequests++; }

// Host substitute for Substrate. It exercises the real routing implementation,
// NOT the iOS injector, SpringBoard internals, notifications or Hello UI.
void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    Method method = class_getInstanceMethod(cls, selector);
    WuqinURLTestCheck(method != NULL, "hook only existing methods");
    *original = method_setImplementation(method, replacement);
    WuqinURLTestHooks++;
}
static void WuqinURLTestRecord(id self, SEL command, id url, BOOL flag) {
    WuqinURLTestLastSelf = self;
    WuqinURLTestLastSelector = command;
    WuqinURLTestLastURL = url;
    WuqinURLTestLastFlag = flag;
}
static BOOL WuqinURLTestPublicBool(id self, SEL command, id url, BOOL flag) {
    WuqinURLTestPublic++;
    WuqinURLTestRecord(self, command, url, flag);
    return flag;
}
static void WuqinURLTestPublicVoidMethod(id self, SEL command, id url, BOOL flag) {
    (void)WuqinURLTestPublicBool(self, command, url, flag);
}
static BOOL WuqinURLTestSendPublic(id self, id url, BOOL flag) {
    SEL sel = NSSelectorFromString(@"applicationOpenURL:publicURLsOnly:");
    if (WuqinURLTestPublicVoid) {
        ((void (*)(id, SEL, id, BOOL))objc_msgSend)(self, sel, url, flag);
        return NO;
    }
    return ((BOOL (*)(id, SEL, id, BOOL))objc_msgSend)(self, sel, url, flag);
}
static BOOL WuqinURLTestSingleBool(id self, SEL command, id url) {
    WuqinURLTestSingle++;
    WuqinURLTestRecord(self, command, url, NO);
    return WuqinURLTestNested ? WuqinURLTestSendPublic(self, url, NO) : NO;
}
static void WuqinURLTestSingleVoidMethod(id self, SEL command, id url) {
    (void)WuqinURLTestSingleBool(self, command, url);
}
static BOOL WuqinURLTestSendSingle(id self, id url) {
    SEL sel = NSSelectorFromString(@"applicationOpenURL:");
    if (WuqinURLTestSingleVoid) {
        ((void (*)(id, SEL, id))objc_msgSend)(self, sel, url);
        return NO;
    }
    return ((BOOL (*)(id, SEL, id))objc_msgSend)(self, sel, url);
}
static void WuqinURLTestReset(void) {
    WuqinURLTestRequests = WuqinURLTestSingle = WuqinURLTestPublic = 0;
    WuqinURLTestLastSelf = nil;
    WuqinURLTestLastURL = nil;
    WuqinURLTestLastSelector = NULL;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        const char *mode = argc > 1 ? argv[1] : "bool";
        WuqinURLTestSingleVoid = strcmp(mode, "void") == 0;
        WuqinURLTestPublicVoid = WuqinURLTestSingleVoid || strcmp(mode, "mixed") == 0;
        BOOL invalid = strncmp(mode, "invalid-", 8) == 0;
        wuqin_shellxhellobridge_installURLRouting(NULL);
        WuqinURLTestCheck(WuqinURLTestHooks == 0, "nil callback does not install");
        wuqin_shellxhellobridge_installURLRouting(WuqinURLTestRequest);
        WuqinURLTestCheck(WuqinURLTestHooks == 0, "missing class is retryable");
        Class cls = objc_allocateClassPair([NSObject class], "SpringBoard", 0);
        WuqinURLTestCheck(cls != Nil, "allocate isolated host SpringBoard substitute");
        const char *single = WuqinURLTestSingleVoid ? "v@:@" : "B@:@";
        const char *publicType = WuqinURLTestPublicVoid ? "v@:@B" : "B@:@B";
        if (strcmp(mode, "invalid-return") == 0) { single = "i@:@"; publicType = "i@:@B"; }
        if (strcmp(mode, "invalid-url") == 0) { single = "B@:q"; publicType = "B@:qB"; }
        if (strcmp(mode, "invalid-arity") == 0) { single = "B@:"; publicType = "B@:@"; }
        if (strcmp(mode, "invalid-flag") == 0) { single = "i@:@"; publicType = "B@:@@"; }
        class_addMethod(cls, NSSelectorFromString(@"applicationOpenURL:"),
            WuqinURLTestSingleVoid ? (IMP)WuqinURLTestSingleVoidMethod : (IMP)WuqinURLTestSingleBool, single);
        class_addMethod(cls, NSSelectorFromString(@"applicationOpenURL:publicURLsOnly:"),
            WuqinURLTestPublicVoid ? (IMP)WuqinURLTestPublicVoidMethod : (IMP)WuqinURLTestPublicBool, publicType);
        objc_registerClassPair(cls);
        wuqin_shellxhellobridge_installURLRouting(WuqinURLTestRequest);
        WuqinURLTestCheck(WuqinURLTestHooks == (invalid ? 0u : 2u), "runtime signature guard");
        wuqin_shellxhellobridge_installURLRouting(WuqinURLTestRequest);
        WuqinURLTestCheck(WuqinURLTestHooks == (invalid ? 0u : 2u), "idempotent installation");
        if (!invalid) {
            id instance = [cls new];
            NSURL *target = [NSURL URLWithString:@"prefs://root=shellx_hello"];
            WuqinURLTestCheck(target != nil, "Foundation can represent canonical URL");
            WuqinURLTestReset();
            BOOL result = WuqinURLTestSendSingle(instance, target);
            WuqinURLTestCheck(WuqinURLTestRequests == 1 && WuqinURLTestSingle == 0 && WuqinURLTestPublic == 0,
                             "recognized single entry consumes once");
            WuqinURLTestCheck(WuqinURLTestSingleVoid || result, "BOOL recognized means accepted");
            for (unsigned flag = 0; flag < 2; flag++) {
                WuqinURLTestReset();
                result = WuqinURLTestSendPublic(instance, target, flag != 0);
                WuqinURLTestCheck(WuqinURLTestRequests == 1 && WuqinURLTestPublic == 0,
                                 "recognized public entry consumes once");
                WuqinURLTestCheck(WuqinURLTestPublicVoid || result, "public BOOL recognized means accepted");
            }
            NSArray *unknown = @[[NSURL URLWithString:@"prefs://root=shellx_freeze"],
                [NSURL URLWithString:@"prefs://root=shellx_full"],
                [NSURL URLWithString:@"prefs://root=shellx_area"],
                [NSURL URLWithString:@"prefs://root=General"],
                [NSURL URLWithString:@"prefs://root=shellx_hello?x=1"],
                [NSURL URLWithString:@"prefs://root=shellx_hello#x"],
                [NSURL URLWithString:@"https://example.com/"],
                @"prefs://root=shellx_hello", [NSObject new], [NSNull null]];
            WuqinURLTestNested = YES;
            for (id item in unknown) {
                id value = item == [NSNull null] ? nil : item;
                for (unsigned flag = 0; flag < 2; flag++) {
                    WuqinURLTestReset();
                    result = WuqinURLTestSendPublic(instance, value, flag != 0);
                    WuqinURLTestCheck(WuqinURLTestRequests == 0 && WuqinURLTestPublic == 1,
                                     "unknown public URL forwards once");
                    WuqinURLTestCheck(WuqinURLTestLastSelf == instance && WuqinURLTestLastURL == value &&
                        WuqinURLTestLastFlag == (flag != 0) && WuqinURLTestLastSelector ==
                        NSSelectorFromString(@"applicationOpenURL:publicURLsOnly:"), "preserve all original arguments");
                    WuqinURLTestCheck(WuqinURLTestPublicVoid || result == (flag != 0), "preserve original BOOL");
                }
                WuqinURLTestReset();
                result = WuqinURLTestSendSingle(instance, value);
                WuqinURLTestCheck(WuqinURLTestRequests == 0 && WuqinURLTestSingle == 1 && WuqinURLTestPublic == 1,
                                 "unknown URL preserves nested original dispatch chain");
                WuqinURLTestCheck(!result && WuqinURLTestLastURL == value, "nested return and URL unchanged");
            }
        }
        printf("PASS host URL runtime %s: %u assertions (mock Substrate; not iOS/UI)\n", mode, WuqinURLTestPassed);
    }
    return 0;
}
