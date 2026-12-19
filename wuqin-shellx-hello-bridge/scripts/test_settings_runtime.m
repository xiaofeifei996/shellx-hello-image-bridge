#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <UIKit/UIKit.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern void wuqin_shellxhellobridge_installSettingsCommand(void);

static unsigned WuqinChecks;
static unsigned WuqinFailures;
static unsigned WuqinHookCalls;
static NSString *WuqinHostIdentifier;
static Method WuqinBundleIdentifierMethod;
static IMP WuqinOriginalBundleIdentifier;
static Class WuqinSettingsClass;
static UIAlertController *WuqinLastSheet;
static UIAlertController *WuqinVariantSheets[3];
static UIAlertController *WuqinInnerSheet;
static UIAlertController *WuqinOuterSheet;
static id WuqinInnerPresenter;
static id WuqinOuterPresenter;
static NSMutableArray<UIAlertAction *> *WuqinNativeActions;
static UIAlertAction *WuqinNativeCancel;
static NSUInteger WuqinNativeShowCalls;

typedef NS_ENUM(NSUInteger, WuqinScenario) {
    WuqinScenarioStandard,
    WuqinScenarioVariants,
    WuqinScenarioRepeatedCancel,
    WuqinScenarioPreexistingHello,
    WuqinScenarioNested,
    WuqinScenarioNestedException,
    WuqinScenarioDirectException,
    WuqinScenarioNoUI,
};
static WuqinScenario WuqinCurrentScenario;

static void WuqinCheck(BOOL condition, const char *label) {
    if (!condition) {
        fprintf(stderr, "FAIL %s\n", label);
        WuqinFailures++;
    }
    WuqinChecks++;
}

// Host substitute for Substrate: install only the exact IMP requested by the
// production adapter and preserve the real Objective-C method implementation.
void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    WuqinCheck(method != NULL, "hook request names an existing runtime method");
    IMP old = method_setImplementation(method, replacement);
    if (original) *original = old;
    WuqinHookCalls++;
}

static NSString *WuqinFakeBundleIdentifier(id self, SEL command) {
    (void)self;
    (void)command;
    return WuqinHostIdentifier;
}

@interface WuqinTestAlertController : UIViewController
@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, copy, nullable) NSString *message;
@property (nonatomic) UIAlertControllerStyle preferredStyle;
@property (nonatomic, strong) NSMutableArray<UIAlertAction *> *mutableActions;
@property (nonatomic, copy) NSArray<UIAlertAction *> *actions;
- (instancetype)initWithTitle:(nullable NSString *)title
                      message:(nullable NSString *)message
               preferredStyle:(UIAlertControllerStyle)style;
@end

@implementation UIViewController
- (void)presentViewController:(UIViewController *)viewController
                     animated:(BOOL)animated
                   completion:(void (^)(void))completion {
    (void)animated;
    self.presentedViewController = viewController;
    self.presentationCount++;
    if (completion) completion();
}
@end

@interface UIAlertAction ()
@property (nonatomic, copy, readwrite) NSString *title;
@property (nonatomic, readwrite) UIAlertActionStyle style;
@property (nonatomic, copy, nullable) UIAlertActionHandler handler;
@end

@implementation UIAlertAction
+ (instancetype)actionWithTitle:(NSString *)title
                          style:(UIAlertActionStyle)style
                        handler:(void (^)(UIAlertAction *))handler {
    UIAlertAction *action = [self new];
    action.title = title;
    action.style = style;
    action.handler = handler;
    return action;
}
- (void)trigger {
    if (self.handler) self.handler(self);
}
@end

@implementation WuqinTestAlertController
- (instancetype)initWithTitle:(NSString *)title
                      message:(NSString *)message
               preferredStyle:(UIAlertControllerStyle)style {
    self = [super init];
    if (self) {
        _title = [title copy];
        _message = [message copy];
        _preferredStyle = style;
        _mutableActions = [NSMutableArray array];
    }
    return self;
}
+ (instancetype)alertControllerWithTitle:(NSString *)title
                                  message:(NSString *)message
                           preferredStyle:(UIAlertControllerStyle)style {
    return [[self alloc] initWithTitle:title message:message preferredStyle:style];
}
- (NSArray<UIAlertAction *> *)actions {
    return [self.mutableActions copy];
}
- (void)addAction:(UIAlertAction *)action {
    [self.mutableActions addObject:action];
}
@end

@implementation UIPasteboard
+ (instancetype)generalPasteboard {
    static UIPasteboard *pasteboard;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ pasteboard = [self new]; });
    return pasteboard;
}
@end

static void WuqinAlertAddAction(id receiver, SEL command, UIAlertAction *action) {
    (void)command;
    [((WuqinTestAlertController *)receiver).mutableActions addObject:action];
}

static Class WuqinRegisterAlertClass(BOOL wrongAddActionABI) {
    Class cls = objc_getClass("UIAlertController");
    WuqinCheck(cls == Nil, "fixture starts without a UIKit UIAlertController class");
    cls = objc_allocateClassPair([WuqinTestAlertController class], "UIAlertController", 0);
    WuqinCheck(cls != Nil, "allocate dynamic UIAlertController substitute");
    IMP implementation = wrongAddActionABI
        ? imp_implementationWithBlock(^(__unused id receiver, int value) {
              (void)receiver;
              (void)value;
          })
        : (IMP)WuqinAlertAddAction;
    const char *encoding = wrongAddActionABI ? "v@:i" : "v@:@";
    WuqinCheck(class_addMethod(cls, @selector(addAction:), implementation, encoding),
               "install own addAction with selected runtime encoding");
    objc_registerClassPair(cls);
    return cls;
}

static void WuqinSendAddAction(id alert, UIAlertAction *action) {
    ((void (*)(id, SEL, id))objc_msgSend)(alert, @selector(addAction:), action);
}

static UIAlertController *WuqinMakeSheet(NSString *title, NSString *message,
                                          UIAlertControllerStyle style) {
    Class cls = objc_getClass("UIAlertController");
    SEL selector = NSSelectorFromString(@"alertControllerWithTitle:message:preferredStyle:");
    return ((id (*)(id, SEL, id, id, NSInteger))objc_msgSend)(cls, selector,
                                                              title, message, style);
}

static UIAlertAction *WuqinMakeAction(NSString *title, UIAlertActionStyle style) {
    return [UIAlertAction actionWithTitle:title style:style handler:nil];
}

static void WuqinStartNativeSheet(id presenter, NSString *title, NSString *message,
                                  UIAlertControllerStyle style, BOOL twelveRows,
                                  BOOL preexistingHello, BOOL repeatedCancel,
                                  UIAlertController **result) {
    UIAlertController *sheet = WuqinMakeSheet(title, message, style);
    if (twelveRows) {
        WuqinNativeActions = [NSMutableArray array];
        for (NSUInteger index = 0; index < 12; index++) {
            NSString *rowTitle = [NSString stringWithFormat:@"native-%02lu", (unsigned long)index];
            UIAlertAction *row = WuqinMakeAction(rowTitle, UIAlertActionStyleDefault);
            [WuqinNativeActions addObject:row];
            WuqinSendAddAction(sheet, row);
        }
    }
    if (preexistingHello) {
        WuqinSendAddAction(sheet, WuqinMakeAction(
            @"Hello 截图：prefs://root=shellx_hello", UIAlertActionStyleDefault));
    }
    UIAlertAction *cancel = WuqinMakeAction(@"native-cancel", UIAlertActionStyleCancel);
    WuqinNativeCancel = cancel;
    WuqinSendAddAction(sheet, cancel);
    if (repeatedCancel) WuqinSendAddAction(sheet, cancel);
    (void)presenter;
    WuqinLastSheet = sheet;
    if (result) *result = sheet;
}

static void WuqinNativeShow(id self, SEL command) {
    (void)command;
    WuqinNativeShowCalls++;
    if (WuqinCurrentScenario == WuqinScenarioNoUI) return;
    if (WuqinCurrentScenario == WuqinScenarioDirectException) {
        @throw [NSException exceptionWithName:@"FixtureShowException"
                                       reason:@"intentional original show failure"
                                     userInfo:nil];
    }
    if (WuqinCurrentScenario == WuqinScenarioNestedException) {
        if (self == WuqinOuterPresenter) {
            @try {
                ((void (*)(id, SEL))objc_msgSend)(WuqinInnerPresenter,
                                                  NSSelectorFromString(@"showURLSchemes"));
            } @catch (__unused NSException *exception) {
                // The outer public method continues after the nested failure.
            }
            WuqinStartNativeSheet(self, @"调用指令", @"点击直接复制对应URL指令。",
                                  UIAlertControllerStyleActionSheet, YES, NO, NO,
                                  &WuqinOuterSheet);
            return;
        }
        @throw [NSException exceptionWithName:@"FixtureNestedException"
                                       reason:@"intentional nested show failure"
                                     userInfo:nil];
    }
    if (WuqinCurrentScenario == WuqinScenarioNested) {
        if (self == WuqinOuterPresenter) {
            ((void (*)(id, SEL))objc_msgSend)(WuqinInnerPresenter,
                                              NSSelectorFromString(@"showURLSchemes"));
            WuqinStartNativeSheet(self, @"调用指令", @"点击直接复制对应URL指令。",
                                  UIAlertControllerStyleActionSheet, YES, NO, NO,
                                  &WuqinOuterSheet);
        } else {
            WuqinStartNativeSheet(self, @"调用指令", @"点击直接复制对应URL指令。",
                                  UIAlertControllerStyleActionSheet, YES, NO, NO,
                                  &WuqinInnerSheet);
        }
        return;
    }
    if (WuqinCurrentScenario == WuqinScenarioVariants) {
        WuqinStartNativeSheet(self, @"调用指令", @"别的说明。",
                              UIAlertControllerStyleActionSheet, NO, NO, NO,
                              &WuqinVariantSheets[0]);
        WuqinStartNativeSheet(self, @"其他标题", @"点击直接复制对应URL指令。",
                              UIAlertControllerStyleActionSheet, NO, NO, NO,
                              &WuqinVariantSheets[1]);
        WuqinStartNativeSheet(self, @"调用指令", @"点击直接复制对应URL指令。",
                              UIAlertControllerStyleAlert, NO, NO, NO,
                              &WuqinVariantSheets[2]);
        return;
    }
    BOOL repeated = WuqinCurrentScenario == WuqinScenarioRepeatedCancel;
    BOOL preexisting = WuqinCurrentScenario == WuqinScenarioPreexistingHello;
    WuqinStartNativeSheet(self, @"调用指令", @"点击直接复制对应URL指令。",
                          UIAlertControllerStyleActionSheet, YES, preexisting,
                          repeated, &WuqinLastSheet);
}

static int WuqinWrongShowReturn(id self, SEL command) {
    WuqinNativeShow(self, command);
    return 1;
}
static void WuqinWrongShowArity(id self, SEL command, int value) {
    (void)value;
    WuqinNativeShow(self, command);
}

static Class WuqinRegisterSettingsClass(NSString *mode) {
    Class cls = objc_getClass("SSAreaSettingsController");
    WuqinCheck(cls == Nil, "fixture starts without the target Settings controller");
    cls = objc_allocateClassPair([UIViewController class], "SSAreaSettingsController", 0);
    WuqinCheck(cls != Nil, "allocate dynamic Settings controller substitute");
    if (![mode isEqualToString:@"missing-show"]) {
        IMP implementation = (IMP)WuqinNativeShow;
        const char *types = "v@:";
        if ([mode isEqualToString:@"wrong-show-return"]) {
            implementation = (IMP)WuqinWrongShowReturn;
            types = "i@:";
        } else if ([mode isEqualToString:@"wrong-show-arity"]) {
            implementation = (IMP)WuqinWrongShowArity;
            types = "v@:i";
        }
        WuqinCheck(class_addMethod(cls, NSSelectorFromString(@"showURLSchemes"),
                                   implementation, types),
                   "register requested showURLSchemes runtime signature");
    }
    objc_registerClassPair(cls);
    WuqinSettingsClass = cls;
    return cls;
}

static id WuqinNewPresenter(void) {
    return [WuqinSettingsClass new];
}
static void WuqinSendShow(id presenter) {
    ((void (*)(id, SEL))objc_msgSend)(presenter, NSSelectorFromString(@"showURLSchemes"));
}

static NSArray<UIAlertAction *> *WuqinActionsWithTitle(UIAlertController *sheet,
                                                        NSString *title) {
    NSPredicate *predicate = [NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *bindings) {
        (void)bindings;
        return [[(UIAlertAction *)object title] isEqualToString:title];
    }];
    return [sheet.actions filteredArrayUsingPredicate:predicate];
}

static NSUInteger WuqinHelloCount(UIAlertController *sheet) {
    return WuqinActionsWithTitle(sheet, @"Hello 截图：prefs://root=shellx_hello").count;
}

static UIAlertAction *WuqinHelloAction(UIAlertController *sheet) {
    NSArray<UIAlertAction *> *matches = WuqinActionsWithTitle(
        sheet, @"Hello 截图：prefs://root=shellx_hello");
    return matches.count == 1 ? matches.firstObject : nil;
}

static void WuqinCheckNativeOrder(UIAlertController *sheet, const char *prefix) {
    NSArray<UIAlertAction *> *actions = sheet.actions;
    WuqinCheck(actions.count == 14, prefix);
    if (actions.count != 14 || WuqinNativeActions.count != 12) return;
    for (NSUInteger index = 0; index < 12; index++) {
        WuqinCheck(actions[index] == WuqinNativeActions[index],
                   "native action object and order remain unchanged");
    }
    WuqinCheck(WuqinHelloCount(sheet) == 1, "one complete Hello action is present");
    WuqinCheck(actions[12] == WuqinHelloAction(sheet),
               "Hello action is inserted after native rows");
    WuqinCheck(actions[13] == WuqinNativeCancel,
               "original native cancel object remains last");
}

static void WuqinTestClick(UIAlertController *sheet, id presenter) {
    UIAlertAction *hello = WuqinHelloAction(sheet);
    WuqinCheck(hello != nil, "find the added Hello action");
    if (!hello) return;
    WuqinCheck(hello.style == UIAlertActionStyleDefault,
               "added Hello action uses the default style");
    UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
    pasteboard.string = nil;
    [hello trigger];
    WuqinCheck([pasteboard.string isEqualToString:@"prefs://root=shellx_hello"],
               "action writes only the exact deep link to pasteboard");
    WuqinCheck([presenter presentationCount] == 1,
               "action presents confirmation from its original presenter");
    UIViewController *confirmation = [presenter presentedViewController];
    WuqinCheck([confirmation isKindOfClass:objc_getClass("UIAlertController")],
               "confirmation is represented by an alert controller");
    UIAlertController *alert = (UIAlertController *)confirmation;
    WuqinCheck([alert.title isEqualToString:@"已复制"] &&
               [alert.message isEqualToString:@"prefs://root=shellx_hello"] &&
               alert.preferredStyle == UIAlertControllerStyleAlert,
               "confirmation title, URL, and alert style match the public behavior");
    WuqinCheck(alert.actions.count == 1 &&
               [alert.actions[0].title isEqualToString:@"嗯嗯"] &&
               alert.actions[0].style == UIAlertActionStyleCancel,
               "confirmation retains its single cancel button");
}

static void WuqinTestStandardAndVariants(void) {
    id presenter = WuqinNewPresenter();
    WuqinCurrentScenario = WuqinScenarioStandard;
    WuqinSendShow(presenter);
    WuqinCheckNativeOrder(WuqinLastSheet, "native rows plus Hello and cancel count");
    WuqinTestClick(WuqinLastSheet, presenter);

    WuqinCurrentScenario = WuqinScenarioVariants;
    WuqinSendShow(presenter);
    for (NSUInteger index = 0; index < 3; index++) {
        WuqinCheck(WuqinVariantSheets[index] != nil &&
                   WuqinHelloCount(WuqinVariantSheets[index]) == 0,
                   "nonmatching title, message, or style is not modified");
    }

    WuqinCurrentScenario = WuqinScenarioRepeatedCancel;
    WuqinSendShow(presenter);
    WuqinCheck(WuqinLastSheet.actions.count == 15 && WuqinHelloCount(WuqinLastSheet) == 1,
               "repeated cancel insertion into one sheet adds Hello only once");

    WuqinCurrentScenario = WuqinScenarioPreexistingHello;
    WuqinSendShow(presenter);
    WuqinCheck(WuqinHelloCount(WuqinLastSheet) == 1,
               "a preexisting complete Hello title is not duplicated");

    WuqinCurrentScenario = WuqinScenarioStandard;
    WuqinSendShow(presenter);
    UIAlertController *first = WuqinLastSheet;
    WuqinSendShow(presenter);
    WuqinCheck(WuqinLastSheet != first && WuqinHelloCount(first) == 1 &&
               WuqinHelloCount(WuqinLastSheet) == 1,
               "each newly opened matching sheet gets one action");
}

static void WuqinTestNestedAndExceptions(void) {
    WuqinOuterPresenter = WuqinNewPresenter();
    WuqinInnerPresenter = WuqinNewPresenter();
    WuqinCurrentScenario = WuqinScenarioNested;
    WuqinSendShow(WuqinOuterPresenter);
    WuqinCheck(WuqinHelloCount(WuqinInnerSheet) == 1 &&
               WuqinHelloCount(WuqinOuterSheet) == 1,
               "nested matching calls each modify their own sheet");
    WuqinTestClick(WuqinInnerSheet, WuqinInnerPresenter);
    WuqinTestClick(WuqinOuterSheet, WuqinOuterPresenter);

    WuqinOuterSheet = nil;
    WuqinInnerSheet = nil;
    WuqinCurrentScenario = WuqinScenarioNestedException;
    WuqinSendShow(WuqinOuterPresenter);
    WuqinCheck(WuqinHelloCount(WuqinOuterSheet) == 1,
               "outer active presenter is restored after a nested exception");
    WuqinTestClick(WuqinOuterSheet, WuqinOuterPresenter);

    BOOL caught = NO;
    WuqinCurrentScenario = WuqinScenarioDirectException;
    @try {
        WuqinSendShow(WuqinOuterPresenter);
    } @catch (__unused NSException *exception) {
        caught = YES;
    }
    WuqinCheck(caught, "original show exception remains observable");
    UIAlertController *outside = WuqinMakeSheet(@"调用指令", @"点击直接复制对应URL指令。",
                                                  UIAlertControllerStyleActionSheet);
    WuqinSendAddAction(outside, WuqinMakeAction(@"native-cancel", UIAlertActionStyleCancel));
    WuqinCheck(WuqinHelloCount(outside) == 0,
               "action additions after an exception are outside the active scope");
}

@interface WuqinThreadCall : NSObject
@property (nonatomic, strong) id presenter;
@property (nonatomic, strong) NSCondition *condition;
@property (nonatomic) BOOL finished;
- (void)run;
@end
@implementation WuqinThreadCall
- (void)run {
    @autoreleasepool { WuqinSendShow(self.presenter); }
    [self.condition lock];
    self.finished = YES;
    [self.condition signal];
    [self.condition unlock];
}
@end

static void WuqinTestNonMainAndWeakPresenter(void) {
    WuqinCurrentScenario = WuqinScenarioStandard;
    WuqinThreadCall *call = [WuqinThreadCall new];
    call.presenter = WuqinNewPresenter();
    call.condition = [NSCondition new];
    NSThread *thread = [[NSThread alloc] initWithTarget:call selector:@selector(run) object:nil];
    [thread start];
    [call.condition lock];
    while (!call.finished) [call.condition wait];
    [call.condition unlock];
    WuqinCheck(WuqinLastSheet.actions.count == 13 && WuqinHelloCount(WuqinLastSheet) == 0,
               "a non-main-thread show passes through without insertion");

    __weak UIViewController *weakPresenter = nil;
    __strong UIAlertAction *retainedAction = nil;
    @autoreleasepool {
        id temporaryPresenter = WuqinNewPresenter();
        weakPresenter = temporaryPresenter;
        WuqinSendShow(temporaryPresenter);
        retainedAction = WuqinHelloAction(WuqinLastSheet);
        WuqinCheck(retainedAction != nil, "retain action while releasing its presenter");
    }
    WuqinCheck(weakPresenter == nil, "fixture presenter is released before handler invocation");
    UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
    pasteboard.string = nil;
    [retainedAction trigger];
    WuqinCheck([pasteboard.string isEqualToString:@"prefs://root=shellx_hello"],
               "handler still writes the exact URL after presenter release");
    WuqinCheck(weakPresenter == nil,
               "handler does not resurrect or present from a released presenter");
}

static void WuqinPumpMainQueue(void) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:0.25];
    while ([deadline timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
}

static void WuqinPostBundleDidLoad(void) {
    [[NSNotificationCenter defaultCenter] postNotificationName:NSBundleDidLoadNotification
                                                        object:nil];
    WuqinPumpMainQueue();
}

static void WuqinTestHostIsolation(NSString *mode) {
    WuqinHostIdentifier = [mode isEqualToString:@"springboard"]
        ? @"com.apple.springboard" : @"com.example.other";
    WuqinRegisterAlertClass(NO);
    WuqinRegisterSettingsClass(@"valid");
    wuqin_shellxhellobridge_installSettingsCommand();
    WuqinCheck(WuqinHookCalls == 0, "non-Preferences host installs no hooks");
    WuqinPostBundleDidLoad();
    WuqinCheck(WuqinHookCalls == 0, "bundle notifications cannot bypass host isolation");
}

static void WuqinTestDelayedClass(void) {
    WuqinHostIdentifier = @"com.apple.Preferences";
    WuqinRegisterAlertClass(NO);
    wuqin_shellxhellobridge_installSettingsCommand();
    WuqinCheck(WuqinHookCalls == 1,
               "target show hook remains pending while the controller is absent");
    WuqinRegisterSettingsClass(@"valid");
    WuqinPostBundleDidLoad();
    WuqinCheck(WuqinHookCalls == 2,
               "bundle-load notification installs both hooks after class registration");
    WuqinCurrentScenario = WuqinScenarioStandard;
    id presenter = WuqinNewPresenter();
    WuqinSendShow(presenter);
    WuqinCheck(WuqinHelloCount(WuqinLastSheet) == 1,
               "delayed-loaded target receives the matching sheet action");
}

static void WuqinTestRejectedSignatures(NSString *mode) {
    WuqinHostIdentifier = @"com.apple.Preferences";
    WuqinRegisterAlertClass([mode isEqualToString:@"wrong-add-action"]);
    WuqinRegisterSettingsClass(mode);
    wuqin_shellxhellobridge_installSettingsCommand();
    if ([mode isEqualToString:@"wrong-add-action"]) {
        WuqinCheck(WuqinHookCalls == 1,
                   "incompatible addAction ABI is rejected while valid show hook remains usable");
        WuqinCurrentScenario = WuqinScenarioNoUI;
        WuqinSendShow(WuqinNewPresenter());
        WuqinCheck(WuqinNativeShowCalls == 1,
                   "valid show hook forwards to the original method");
    } else if ([mode isEqualToString:@"missing-show"]) {
        WuqinCheck(WuqinHookCalls == 1,
                   "missing show hook remains pending while the method is absent");
        WuqinCheck(class_addMethod(WuqinSettingsClass,
                                   NSSelectorFromString(@"showURLSchemes"),
                                   (IMP)WuqinNativeShow, "v@:"),
                   "make delayed show method available after an initial signature miss");
        WuqinPostBundleDidLoad();
        WuqinCheck(WuqinHookCalls == 2,
                   "observer remains until both hooks can be installed");
        WuqinCurrentScenario = WuqinScenarioStandard;
        WuqinSendShow(WuqinNewPresenter());
        WuqinCheck(WuqinHelloCount(WuqinLastSheet) == 1,
                   "re-tried target controller receives one matching action");
    } else {
        WuqinCheck(WuqinHookCalls == 1,
                   "incompatible show signature is rejected while addAction remains usable");
    }
}

static void WuqinTestNormal(BOOL duplicateInstall) {
    WuqinHostIdentifier = @"com.apple.Preferences";
    WuqinRegisterAlertClass(NO);
    WuqinRegisterSettingsClass(@"valid");
    wuqin_shellxhellobridge_installSettingsCommand();
    WuqinCheck(WuqinHookCalls == 2, "valid host signatures install both hooks");
    if (duplicateInstall) {
        wuqin_shellxhellobridge_installSettingsCommand();
        WuqinCheck(WuqinHookCalls == 2, "repeated installation does not hook twice");
    }
    WuqinTestStandardAndVariants();
    WuqinTestNestedAndExceptions();
    WuqinTestNonMainAndWeakPresenter();
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *mode = argc > 1 ? [NSString stringWithUTF8String:argv[1]] : @"normal";
        WuqinBundleIdentifierMethod = class_getInstanceMethod([NSBundle class],
                                                               @selector(bundleIdentifier));
        WuqinCheck(WuqinBundleIdentifierMethod != NULL,
                   "Foundation exposes bundleIdentifier for host substitution");
        WuqinOriginalBundleIdentifier = method_setImplementation(
            WuqinBundleIdentifierMethod, (IMP)WuqinFakeBundleIdentifier);
        WuqinCheck(WuqinOriginalBundleIdentifier != NULL,
                   "install bundle identifier runtime substitution");

        if ([mode isEqualToString:@"other"] || [mode isEqualToString:@"springboard"]) {
            WuqinTestHostIsolation(mode);
        } else if ([mode isEqualToString:@"no-class"]) {
            WuqinTestDelayedClass();
        } else if ([mode isEqualToString:@"missing-show"] ||
                   [mode isEqualToString:@"wrong-show-return"] ||
                   [mode isEqualToString:@"wrong-show-arity"] ||
                   [mode isEqualToString:@"wrong-add-action"]) {
            WuqinTestRejectedSignatures(mode);
        } else if ([mode isEqualToString:@"normal"]) {
            WuqinTestNormal(NO);
        } else if ([mode isEqualToString:@"duplicate"]) {
            WuqinTestNormal(YES);
        } else {
            fprintf(stderr, "unknown test mode: %s\n", mode.UTF8String);
            return 2;
        }
        method_setImplementation(WuqinBundleIdentifierMethod,
                                 WuqinOriginalBundleIdentifier);
        if (WuqinFailures != 0) {
            fprintf(stderr, "FAIL Settings host runtime %s: %u/%u assertions failed\n",
                    mode.UTF8String, WuqinFailures, WuqinChecks);
            return 1;
        }
        printf("PASS Settings host runtime %s: %u assertions "
               "(mock UIKit/Substrate; not iOS)\n",
               mode.UTF8String, WuqinChecks);
    }
    return 0;
}
