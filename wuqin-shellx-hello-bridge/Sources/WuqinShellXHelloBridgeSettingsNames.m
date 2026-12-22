#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>
#import <dispatch/dispatch.h>
#include <notify.h>
#include <fcntl.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#import "WuqinShellXHelloBridgeMetadata.h"
#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
#import <roothide.h>
#endif

// Preferences reads SHELLX's native metadata snapshot on the two name pages,
// requests a metadata-only refresh from SpringBoard, then consumes completion.
// It never opens a screenshot or changes menu selections and aliases.
static NSString * const WuqinShellXSettingsNamesSnapshot = @"/var/mobile/Library/Preferences/com.iosdump.screenshotshell.media/shellx_plugins.plist";
static NSString * const WuqinShellXSettingsNamesAction1 = @"cn.zqbb.snapper3.plugin.ai.action.1";
static NSString * const WuqinShellXSettingsNamesAction2 = @"cn.zqbb.snapper3.plugin.ai.action.2";
static NSString * const WuqinShellXSettingsNamesAction3 = @"cn.zqbb.snapper3.plugin.ai.action.3";
static NSString * const WuqinShellXSettingsNamesAction4 = @"cn.zqbb.snapper3.plugin.ai.action.4";
static NSArray<NSString *> *wuqin_shellxsettingsnames_actions(void) {
    return @[WuqinShellXSettingsNamesAction1, WuqinShellXSettingsNamesAction2,
             WuqinShellXSettingsNamesAction3, WuqinShellXSettingsNamesAction4];
}
static const NSUInteger WuqinShellXSettingsNamesMaxBytes = 512 * 1024;
static id WuqinShellXSettingsNamesBundleObserver;
static int WuqinShellXSettingsNamesCompletionToken;
static BOOL WuqinShellXSettingsNamesCompletionRegistered;
static NSUInteger WuqinShellXSettingsNamesAppearance;
static char WuqinShellXSettingsNamesRequestGenerationKey;
static char WuqinShellXSettingsNamesBaselineNamesKey;
static char WuqinShellXSettingsNamesBaselineValidKey;
static NSHashTable<UIViewController *> *WuqinShellXSettingsNamesVisibleLists;
static NSHashTable<UIViewController *> *WuqinShellXSettingsNamesVisibleMenus;
static void (*WuqinShellXSettingsNamesListAppear)(id, SEL, BOOL);
static void (*WuqinShellXSettingsNamesMenuAppear)(id, SEL, BOOL);
static UITableViewCell *(*WuqinShellXSettingsNamesMenuCell)(id, SEL, UITableView *, NSIndexPath *);

static NSString *wuqin_shellxsettingsnames_path(void) {
#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
    return jbroot(WuqinShellXSettingsNamesSnapshot);
#else
    return WuqinShellXSettingsNamesSnapshot;
#endif
}

// One bounded, read-only snapshot read per page visit; the cell factory does no IO.
// NO means unavailable/invalid; YES with an empty dictionary is a valid empty snapshot.
static BOOL wuqin_shellxsettingsnames_read(NSDictionary<NSString *, NSString *> **output) {
    if (!output) return NO;
    *output = nil;
    NSString *path = wuqin_shellxsettingsnames_path();
    if (!path) return NO;
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return NO;
    struct stat info;
    if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode) || info.st_size <= 0 ||
        info.st_size > (off_t)WuqinShellXSettingsNamesMaxBytes) {
        close(fd);
        return NO;
    }
    NSFileHandle *file = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    NSData *data = [file readDataUpToLength:WuqinShellXSettingsNamesMaxBytes + 1 error:NULL];
    if (data.length != (NSUInteger)info.st_size) return NO;
    id rows = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    if (![rows isKindOfClass:[NSArray class]]) return NO;

    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableSet *duplicates = [NSMutableSet set];
    for (id row in rows) {
        if (![row isKindOfClass:[NSDictionary class]]) continue;
        id identifier = row[@"identifier"];
        if (![identifier isKindOfClass:[NSString class]] ||
            ![wuqin_shellxsettingsnames_actions() containsObject:identifier]) continue;
        if ([seen containsObject:identifier]) {
            [duplicates addObject:identifier];
            [names removeObjectForKey:identifier];
            continue;
        }
        [seen addObject:identifier];
        id candidate = row[@"name"];
        if ([candidate isKindOfClass:[NSString class]] && [candidate length] > 0 && [candidate length] <= 256)
            names[identifier] = candidate;
    }
    [names removeObjectsForKeys:duplicates.allObjects];
    *output = [names copy];
    return YES;
}

static void wuqin_shellxsettingsnames_title(id controller, UITableViewCell *cell, NSIndexPath *indexPath,
                                            NSDictionary *names, NSDictionary *previous) {
    if (!cell || !indexPath || (!names.count && !previous.count)) return;
    NSArray *items = ((id (*)(id, SEL))objc_msgSend)(controller, NSSelectorFromString(@"items"));
    if (![items isKindOfClass:[NSArray class]]) return;
    NSInteger index = ((NSInteger (*)(id, SEL, id))objc_msgSend)(controller, NSSelectorFromString(@"ss_flatIndex:"), indexPath);
    if (index < 0 || (NSUInteger)index >= items.count) return;
    id item = items[(NSUInteger)index];
    if (![item isKindOfClass:[NSDictionary class]] || item[@"customName"] != nil) return;
    NSString *rowID = item[@"id"];
    if (![rowID isKindOfClass:[NSString class]] || ![rowID hasPrefix:@"plugin_"]) return;
    NSString *identifier = [rowID substringFromIndex:[@"plugin_" length]];
    if (![wuqin_shellxsettingsnames_actions() containsObject:identifier]) return;
    NSString *name = names[identifier];
    // If a previously overlaid name vanished, restore the visible cell's native default.
    if (!name && previous[identifier]) name = item[@"name"];
    if ([name isKindOfClass:[NSString class]] && ![cell.textLabel.text isEqualToString:name]) cell.textLabel.text = name;
}

static Class WuqinShellXSettingsNamesListClass;
static Class WuqinShellXSettingsNamesMenuClass;
static char WuqinShellXSettingsNamesPageNamesKey;

static UITableViewCell *wuqin_shellxsettingsnames_cell(id self, SEL cmd, UITableView *table, NSIndexPath *indexPath) {
    UITableViewCell *cell = WuqinShellXSettingsNamesMenuCell(self, cmd, table, indexPath);
    if ([NSThread isMainThread] && object_getClass(self) == WuqinShellXSettingsNamesMenuClass) {
        NSDictionary *names = objc_getAssociatedObject(self, &WuqinShellXSettingsNamesPageNamesKey);
        wuqin_shellxsettingsnames_title(self, cell, indexPath, names, nil);
    }
    return cell;
}

static BOOL wuqin_shellxsettingsnames_pageIsVisible(UIViewController *controller) {
    return controller && controller.isViewLoaded && controller.view.window &&
        (!controller.navigationController || controller.navigationController.topViewController == controller) &&
        !controller.presentedViewController;
}

static void wuqin_shellxsettingsnames_applyMenuNames(UIViewController *controller, NSDictionary *names) {
    if (![names isKindOfClass:[NSDictionary class]] || !wuqin_shellxsettingsnames_pageIsVisible(controller) ||
        object_getClass(controller) != WuqinShellXSettingsNamesMenuClass) return;
    NSDictionary *previous = objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesPageNamesKey);
    objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesPageNamesKey,
                             names, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UITableView *table = ((id (*)(id, SEL))objc_msgSend)(controller, @selector(tableView));
    if (![table isKindOfClass:[UITableView class]]) return;
    // Change only existing labels, preserving native items, aliases and editing state.
    for (UITableViewCell *cell in table.visibleCells)
        wuqin_shellxsettingsnames_title(controller, cell, [table indexPathForCell:cell], names, previous);
}

static void wuqin_shellxsettingsnames_refreshVisiblePagesWithNames(NSDictionary *names) {
    if (![NSThread isMainThread] || ![names isKindOfClass:[NSDictionary class]]) return;
    for (UIViewController *list in WuqinShellXSettingsNamesVisibleLists.allObjects) {
        if (wuqin_shellxsettingsnames_pageIsVisible(list) &&
            object_getClass(list) == WuqinShellXSettingsNamesListClass)
            ((void (*)(id, SEL))objc_msgSend)(list, NSSelectorFromString(@"reloadSpecifiers"));
    }
    for (UIViewController *menu in WuqinShellXSettingsNamesVisibleMenus.allObjects)
        wuqin_shellxsettingsnames_applyMenuNames(menu, names);
}

static BOOL wuqin_shellxsettingsnames_snapshotConfirmsActionChange(NSDictionary *current,
                                                                    NSDictionary *baseline,
                                                                    BOOL baselineValid) {
    if (![current isKindOfClass:[NSDictionary class]]) return NO;
    for (NSString *identifier in wuqin_shellxsettingsnames_actions()) {
        NSString *currentName = current[identifier];
        NSString *baselineName = baseline[identifier];
        BOOL currentValid = [currentName isKindOfClass:[NSString class]] && currentName.length > 0;
        if (!baselineValid && currentValid) return YES;
        if (baselineValid && ((currentValid != ([baselineName isKindOfClass:[NSString class]] && baselineName.length > 0)) ||
            (currentValid && ![currentName isEqualToString:baselineName]))) return YES;
    }
    return NO;
}

static void wuqin_shellxsettingsnames_cancelChangedPageRetries(NSDictionary *current) {
    for (UIViewController *controller in WuqinShellXSettingsNamesVisibleLists.allObjects) {
        if (!wuqin_shellxsettingsnames_pageIsVisible(controller)) continue;
        NSDictionary *baseline = objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineNamesKey);
        BOOL valid = [objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineValidKey) boolValue];
        if (wuqin_shellxsettingsnames_snapshotConfirmsActionChange(current, baseline, valid))
            objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesRequestGenerationKey,
                                     @(++WuqinShellXSettingsNamesAppearance), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIViewController *controller in WuqinShellXSettingsNamesVisibleMenus.allObjects) {
        if (!wuqin_shellxsettingsnames_pageIsVisible(controller)) continue;
        NSDictionary *baseline = objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineNamesKey);
        BOOL valid = [objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineValidKey) boolValue];
        if (wuqin_shellxsettingsnames_snapshotConfirmsActionChange(current, baseline, valid))
            objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesRequestGenerationKey,
                                     @(++WuqinShellXSettingsNamesAppearance), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void wuqin_shellxsettingsnames_refreshFromValidSnapshot(NSDictionary *names) {
    if (![names isKindOfClass:[NSDictionary class]]) return;
    wuqin_shellxsettingsnames_cancelChangedPageRetries(names);
    wuqin_shellxsettingsnames_refreshVisiblePagesWithNames(names);
}

static void wuqin_shellxsettingsnames_requestRefresh(UIViewController *controller,
                                                       NSUInteger appearance,
                                                       NSDictionary *baseline,
                                                       BOOL baselineValid,
                                                       NSUInteger retry) {
    NSNumber *currentAppearance = objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesRequestGenerationKey);
    if (!wuqin_shellxsettingsnames_pageIsVisible(controller) ||
        currentAppearance.unsignedIntegerValue != appearance) return;
    NSDictionary *current = nil;
    if (wuqin_shellxsettingsnames_read(&current) &&
        wuqin_shellxsettingsnames_snapshotConfirmsActionChange(current, baseline, baselineValid)) {
        wuqin_shellxsettingsnames_refreshFromValidSnapshot(current);
        return;
    }
    (void)notify_post(WUQIN_SHELLX_METADATA_REQUEST);
    if (retry >= 2) return;
    const NSTimeInterval delays[] = {0.8, 1.6};
    __weak UIViewController *weakController = controller;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[retry] * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIViewController *visible = weakController;
        if (visible) wuqin_shellxsettingsnames_requestRefresh(visible, appearance, baseline, baselineValid, retry + 1);
    });
}

static void wuqin_shellxsettingsnames_metadataCompleted(int token) {
    (void)token;
    if (![NSThread isMainThread]) return;
    NSDictionary *names = nil;
    // Completion means only that SpringBoard's attempt returned. Keep bounded
    // retries alive unless a valid snapshot proves action 2 changed.
    if (!wuqin_shellxsettingsnames_read(&names)) return;
    wuqin_shellxsettingsnames_refreshFromValidSnapshot(names);
}

static NSUInteger wuqin_shellxsettingsnames_beginAppearance(UIViewController *controller,
                                                             NSDictionary *baseline,
                                                             BOOL baselineValid) {
    NSUInteger generation = ++WuqinShellXSettingsNamesAppearance;
    objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesRequestGenerationKey,
                             @(generation), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineNamesKey,
                             baseline ?: @{}, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineValidKey,
                             @(baselineValid), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return generation;
}

static void wuqin_shellxsettingsnames_listAppear(id self, SEL cmd, BOOL animated) {
    WuqinShellXSettingsNamesListAppear(self, cmd, animated);
    if (![NSThread isMainThread] || object_getClass(self) != WuqinShellXSettingsNamesListClass) return;
    if (!WuqinShellXSettingsNamesVisibleLists) WuqinShellXSettingsNamesVisibleLists = [NSHashTable weakObjectsHashTable];
    if (!WuqinShellXSettingsNamesVisibleMenus) WuqinShellXSettingsNamesVisibleMenus = [NSHashTable weakObjectsHashTable];
    [WuqinShellXSettingsNamesVisibleLists addObject:self];
    ((void (*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"reloadSpecifiers"));
    NSDictionary *baseline = nil;
    BOOL baselineValid = wuqin_shellxsettingsnames_read(&baseline);
    NSUInteger appearance = wuqin_shellxsettingsnames_beginAppearance(self, baseline, baselineValid);
    wuqin_shellxsettingsnames_requestRefresh(self, appearance, baseline, baselineValid, 0);
}

static void wuqin_shellxsettingsnames_menuAppear(id self, SEL cmd, BOOL animated) {
    WuqinShellXSettingsNamesMenuAppear(self, cmd, animated);
    if (![NSThread isMainThread] || object_getClass(self) != WuqinShellXSettingsNamesMenuClass) return;
    if (!WuqinShellXSettingsNamesVisibleLists) WuqinShellXSettingsNamesVisibleLists = [NSHashTable weakObjectsHashTable];
    if (!WuqinShellXSettingsNamesVisibleMenus) WuqinShellXSettingsNamesVisibleMenus = [NSHashTable weakObjectsHashTable];
    [WuqinShellXSettingsNamesVisibleMenus addObject:self];
    NSDictionary *baseline = nil;
    BOOL baselineValid = wuqin_shellxsettingsnames_read(&baseline);
    NSUInteger appearance = wuqin_shellxsettingsnames_beginAppearance(self, baseline, baselineValid);
    if (baselineValid) wuqin_shellxsettingsnames_applyMenuNames(self, baseline);
    wuqin_shellxsettingsnames_requestRefresh(self, appearance, baseline, baselineValid, 0);
}

static BOOL wuqin_shellxsettingsnames_type(Method method, unsigned index, const char *type) {
    char *actual = index == UINT_MAX ? method_copyReturnType(method) : method_copyArgumentType(method, index);
    BOOL matches = actual && strcmp(actual, type) == 0;
    free(actual);
    return matches;
}

static BOOL wuqin_shellxsettingsnames_signature(Class cls, SEL selector, const char *result,
                                                unsigned count, const char *first, const char *second) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    return method && method_getNumberOfArguments(method) == count &&
        wuqin_shellxsettingsnames_type(method, UINT_MAX, result) &&
        wuqin_shellxsettingsnames_type(method, 0, "@") && wuqin_shellxsettingsnames_type(method, 1, ":") &&
        (!first || wuqin_shellxsettingsnames_type(method, 2, first)) &&
        (!second || wuqin_shellxsettingsnames_type(method, 3, second));
}

static BOOL wuqin_shellxsettingsnames_tryInstall(void) {
    SEL appear = @selector(viewDidAppear:);
    if (!WuqinShellXSettingsNamesListAppear) {
        Class cls = NSClassFromString(@"SSPluginsListController");
        if (wuqin_shellxsettingsnames_signature(cls, appear, "v", 3, @encode(BOOL), NULL) &&
            wuqin_shellxsettingsnames_signature(cls, NSSelectorFromString(@"reloadSpecifiers"), "v", 2, NULL, NULL)) {
            WuqinShellXSettingsNamesListClass = cls;
            MSHookMessageEx(cls, appear, (IMP)wuqin_shellxsettingsnames_listAppear, (IMP *)&WuqinShellXSettingsNamesListAppear);
        }
    }
    if (!WuqinShellXSettingsNamesMenuAppear) {
        Class cls = NSClassFromString(@"SSMenuOrderController");
        SEL cell = @selector(tableView:cellForRowAtIndexPath:);
        if (wuqin_shellxsettingsnames_signature(cls, appear, "v", 3, @encode(BOOL), NULL) &&
            wuqin_shellxsettingsnames_signature(cls, cell, "@", 4, "@", "@") &&
            wuqin_shellxsettingsnames_signature(cls, @selector(tableView), "@", 2, NULL, NULL) &&
            wuqin_shellxsettingsnames_signature(cls, NSSelectorFromString(@"items"), "@", 2, NULL, NULL) &&
            wuqin_shellxsettingsnames_signature(cls, NSSelectorFromString(@"ss_flatIndex:"), @encode(NSInteger), 3, "@", NULL)) {
            WuqinShellXSettingsNamesMenuClass = cls;
            if (!WuqinShellXSettingsNamesMenuCell)
                MSHookMessageEx(cls, cell, (IMP)wuqin_shellxsettingsnames_cell, (IMP *)&WuqinShellXSettingsNamesMenuCell);
            if (WuqinShellXSettingsNamesMenuCell)
                MSHookMessageEx(cls, appear, (IMP)wuqin_shellxsettingsnames_menuAppear, (IMP *)&WuqinShellXSettingsNamesMenuAppear);
        }
    }
    return WuqinShellXSettingsNamesListAppear && WuqinShellXSettingsNamesMenuAppear;
}

static void wuqin_shellxsettingsnames_registerCompletion(void) {
    if (WuqinShellXSettingsNamesCompletionRegistered) return;
    WuqinShellXSettingsNamesCompletionRegistered =
        notify_register_dispatch(WUQIN_SHELLX_METADATA_COMPLETED,
                                 &WuqinShellXSettingsNamesCompletionToken,
                                 dispatch_get_main_queue(), ^(int token) {
            wuqin_shellxsettingsnames_metadataCompleted(token);
        }) == NOTIFY_STATUS_OK;
}

void wuqin_shellxhellobridge_installSettingsNames(void) {
    if (![NSThread isMainThread] || ![[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.Preferences"]) return;
    wuqin_shellxsettingsnames_registerCompletion();
    if (wuqin_shellxsettingsnames_tryInstall()) {
        if (WuqinShellXSettingsNamesBundleObserver) {
            [[NSNotificationCenter defaultCenter] removeObserver:WuqinShellXSettingsNamesBundleObserver];
            WuqinShellXSettingsNamesBundleObserver = nil;
        }
    } else if (!WuqinShellXSettingsNamesBundleObserver) {
        WuqinShellXSettingsNamesBundleObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:NSBundleDidLoadNotification object:nil queue:[NSOperationQueue mainQueue]
                     usingBlock:^(__unused NSNotification *notice) {
            wuqin_shellxhellobridge_installSettingsNames();
        }];
    }
}
