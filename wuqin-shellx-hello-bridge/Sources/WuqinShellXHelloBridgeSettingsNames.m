#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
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
static NSString * const WuqinShellXSettingsNamesPreferences = @"/var/mobile/Library/Preferences/com.iosdump.screenshotshell.plist";
static NSString * const WuqinShellXSettingsNamesStateDomain = @"com.wuqin.shellxhellobridge.namestate";
static NSString * const WuqinShellXSettingsNamesStateKey = @"shared-menu-aliases-v1";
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

static NSString *wuqin_shellxsettingsnames_preferences_path(void) {
#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
    return jbroot(WuqinShellXSettingsNamesPreferences);
#else
    return WuqinShellXSettingsNamesPreferences;
#endif
}

// One bounded, read-only snapshot read per page visit; the cell factory does no IO.
// NO means unavailable/invalid; YES with an empty dictionary is a valid empty snapshot.
BOOL wuqin_shellxsettingsnames_read(NSDictionary<NSString *, NSString *> **output) {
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

    NSMutableDictionary *parsed = [NSMutableDictionary dictionary];
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableSet *duplicate = [NSMutableSet set];
    for (id row in rows) {
        if (![row isKindOfClass:[NSDictionary class]]) continue;
        id identifier = row[@"identifier"];
        if (!WuqinHelloActionIdentifier(identifier)) continue;
        if ([seen containsObject:identifier]) {
            [duplicate addObject:identifier];
            [parsed removeObjectForKey:identifier];
            continue;
        }
        [seen addObject:identifier];
        id candidate = row[@"name"];
        if ([candidate isKindOfClass:[NSString class]] && [candidate length] > 0 && [candidate length] <= 256)
            parsed[identifier] = candidate;
    }
    for (NSString *identifier in duplicate) [parsed removeObjectForKey:identifier];
    *output = [parsed copy];
    return YES;
}

BOOL wuqin_shellxsettingsnames_readMenuAliases(NSString *menuKey,
                                                NSDictionary<NSString *, NSString *> **output) {
    if (!output || ![menuKey isKindOfClass:[NSString class]] || !menuKey.length) return NO;
    *output = nil;
    NSString *path = wuqin_shellxsettingsnames_preferences_path();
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
    id root = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    id rows = [root isKindOfClass:[NSDictionary class]] ? root[menuKey] : nil;
    if (![rows isKindOfClass:[NSArray class]]) return NO;
    NSMutableDictionary *aliases = [NSMutableDictionary dictionary];
    for (id row in rows) {
        if (![row isKindOfClass:[NSDictionary class]]) continue;
        NSString *identifier = WuqinHelloRowIdentifier(row[@"id"]);
        id alias = row[@"customName"];
        NSString *aliasText = [alias isKindOfClass:[NSString class]] ? (NSString *)alias : nil;
        if (identifier && aliasText.length <= 256 && aliasText.length)
            aliases[identifier] = aliasText;
    }
    *output = [aliases copy];
    return YES;
}

static NSDictionary *wuqin_shellxsettingsnames_sharedAliasState(void) {
    CFStringRef domain = (__bridge CFStringRef)WuqinShellXSettingsNamesStateDomain;
    CFStringRef key = (__bridge CFStringRef)WuqinShellXSettingsNamesStateKey;
    (void)CFPreferencesAppSynchronize(domain);
    id value = (__bridge_transfer id)CFPreferencesCopyAppValue(key, domain);
    return [value isKindOfClass:[NSDictionary class]] ? value : @{};
}

static void wuqin_shellxsettingsnames_writeSharedAliasState(NSDictionary *state) {
    CFStringRef domain = (__bridge CFStringRef)WuqinShellXSettingsNamesStateDomain;
    CFStringRef key = (__bridge CFStringRef)WuqinShellXSettingsNamesStateKey;
    CFPreferencesSetAppValue(key, (__bridge CFPropertyListRef)(state ?: @{}), domain);
    (void)CFPreferencesAppSynchronize(domain);
}

// Both SHELLX menu configurations remain untouched. A per-action record keeps
// each menu's prior alias so the changed side can be detected on next display.
// If both sides change between reads, AreaActionMenuConfig is the stable tie-break.
NSDictionary<NSString *, NSString *> *wuqin_shellxsettingsnames_resolveSharedAliases(
    NSDictionary<NSString *, NSString *> *initialAliases,
    NSDictionary<NSString *, NSString *> *actionAliases) {
    BOOL initialAvailable = [initialAliases isKindOfClass:[NSDictionary class]];
    BOOL actionAvailable = [actionAliases isKindOfClass:[NSDictionary class]];
    NSDictionary *oldState = wuqin_shellxsettingsnames_sharedAliasState();
    NSMutableDictionary *newState = [NSMutableDictionary dictionaryWithDictionary:oldState];
    NSMutableDictionary *shared = [NSMutableDictionary dictionary];
    for (NSUInteger action = 1; action <= 4; action++) {
        NSString *identifier = [NSString stringWithFormat:@"cn.zqbb.snapper3.plugin.ai.action.%lu", (unsigned long)action];
        NSDictionary *record = [oldState[identifier] isKindOfClass:[NSDictionary class]] ? oldState[identifier] : nil;
        NSString *oldInitial = [record[@"initial"] isKindOfClass:[NSString class]] ? record[@"initial"] : nil;
        NSString *oldAction = [record[@"action"] isKindOfClass:[NSString class]] ? record[@"action"] : nil;
        id initialValue = initialAvailable ? initialAliases[identifier] : oldInitial;
        id actionValue = actionAvailable ? actionAliases[identifier] : oldAction;
        NSString *initial = [initialValue isKindOfClass:[NSString class]] ? initialValue : @"";
        NSString *actionName = [actionValue isKindOfClass:[NSString class]] ? actionValue : @"";
        BOOL initialChanged = record && initialAvailable && oldInitial && ![oldInitial isEqualToString:initial];
        BOOL actionChanged = record && actionAvailable && oldAction && ![oldAction isEqualToString:actionName];
        NSString *winner = nil;
        if (!record) {
            if (actionAvailable && actionName.length) winner = @"action";
            else if (initialAvailable && initial.length) winner = @"initial";
            else winner = actionAvailable ? @"action" : @"initial";
        } else if (initialChanged && !actionChanged) {
            winner = @"initial";
        } else if (actionChanged) {
            winner = @"action";
        } else {
            winner = [record[@"winner"] isEqual:@"initial"] ? @"initial" : @"action";
        }
        NSString *chosen = nil;
        BOOL winnerAvailable = [winner isEqualToString:@"initial"] ? initialAvailable : actionAvailable;
        if (winnerAvailable) chosen = [winner isEqualToString:@"initial"] ? initial : actionName;
        else if ([record[@"shared"] isKindOfClass:[NSString class]]) chosen = record[@"shared"];
        // If the source is temporarily unreadable, retain its last displayed
        // value. A valid empty alias from the winning source is different: it
        // intentionally clears both displays back to Hello's current title.
        if (chosen) shared[identifier] = chosen;
        if (initialAvailable || actionAvailable) {
            newState[identifier] = @{ @"initial": initial, @"action": actionName,
                                      @"winner": winner ?: @"action", @"shared": chosen ?: @"" };
        }
    }
    if (![oldState isEqualToDictionary:newState]) wuqin_shellxsettingsnames_writeSharedAliasState(newState);
    return [shared copy];
}

static void wuqin_shellxsettingsnames_title(id controller, UITableViewCell *cell, NSIndexPath *indexPath,
                                            NSDictionary *names, NSDictionary *previous) {
    if (!cell || !indexPath || (!names.count && !previous.count)) return;
    NSArray *items = ((id (*)(id, SEL))objc_msgSend)(controller, NSSelectorFromString(@"items"));
    if (![items isKindOfClass:[NSArray class]]) return;
    NSInteger index = ((NSInteger (*)(id, SEL, id))objc_msgSend)(controller, NSSelectorFromString(@"ss_flatIndex:"), indexPath);
    if (index < 0 || (NSUInteger)index >= items.count) return;
    id item = items[(NSUInteger)index];
    if (![item isKindOfClass:[NSDictionary class]]) return;

    NSString *identifier = WuqinHelloRowIdentifier(item[@"id"]);
    if (!identifier) return;
    // SHELLX customName is the user's explicit alias. Keep it stable across
    // Hello metadata refreshes; Hello's current name is only the fallback.
    id alias = item[@"customName"];
    NSString *aliasText = [alias isKindOfClass:[NSString class]] ? (NSString *)alias : nil;
    NSString *name = aliasText.length ? aliasText : names[identifier];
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

static BOOL wuqin_shellxsettingsnames_snapshotChangedForPage(NSDictionary *current,
                                                              NSDictionary *baseline,
                                                              BOOL baselineValid) {
    if (![current isKindOfClass:[NSDictionary class]]) return NO;
    // Hello actions 1..4 share one rule. A page refresh is needed when
    // any tracked name changes, including an action name being removed.
    if (!baselineValid) return YES;
    NSDictionary *old = [baseline isKindOfClass:[NSDictionary class]] ? baseline : @{};
    return ![current isEqualToDictionary:old];
}

static void wuqin_shellxsettingsnames_refreshVisiblePagesWithNames(NSDictionary *names) {
    if (![NSThread isMainThread] || ![names isKindOfClass:[NSDictionary class]]) return;
    for (UIViewController *list in WuqinShellXSettingsNamesVisibleLists.allObjects) {
        if (!wuqin_shellxsettingsnames_pageIsVisible(list) ||
            object_getClass(list) != WuqinShellXSettingsNamesListClass) continue;
        NSDictionary *baseline = objc_getAssociatedObject(list, &WuqinShellXSettingsNamesBaselineNamesKey);
        BOOL baselineValid = [objc_getAssociatedObject(list, &WuqinShellXSettingsNamesBaselineValidKey) boolValue];
        if (!wuqin_shellxsettingsnames_snapshotChangedForPage(names, baseline, baselineValid)) continue;
        ((void (*)(id, SEL))objc_msgSend)(list, NSSelectorFromString(@"reloadSpecifiers"));
        objc_setAssociatedObject(list, &WuqinShellXSettingsNamesBaselineNamesKey,
                                 names, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(list, &WuqinShellXSettingsNamesBaselineValidKey,
                                 @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIViewController *menu in WuqinShellXSettingsNamesVisibleMenus.allObjects) {
        if (!wuqin_shellxsettingsnames_pageIsVisible(menu) ||
            object_getClass(menu) != WuqinShellXSettingsNamesMenuClass) continue;
        NSDictionary *baseline = objc_getAssociatedObject(menu, &WuqinShellXSettingsNamesBaselineNamesKey);
        BOOL baselineValid = [objc_getAssociatedObject(menu, &WuqinShellXSettingsNamesBaselineValidKey) boolValue];
        if (!wuqin_shellxsettingsnames_snapshotChangedForPage(names, baseline, baselineValid)) continue;
        wuqin_shellxsettingsnames_applyMenuNames(menu, names);
        objc_setAssociatedObject(menu, &WuqinShellXSettingsNamesBaselineNamesKey,
                                 names, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(menu, &WuqinShellXSettingsNamesBaselineValidKey,
                                 @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static BOOL wuqin_shellxsettingsnames_snapshotConfirmsTrackedNameChange(NSDictionary *current,
                                                                          NSDictionary *baseline,
                                                                          BOOL baselineValid) {
    if (![current isKindOfClass:[NSDictionary class]]) return NO;
    // A valid non-empty snapshot can prove that at least one Hello name was
    // refreshed. An empty snapshot cannot prove a change after a failed read.
    if (!baselineValid) return current.count > 0;
    NSDictionary *old = [baseline isKindOfClass:[NSDictionary class]] ? baseline : @{};
    return ![current isEqualToDictionary:old];
}

static void wuqin_shellxsettingsnames_cancelChangedPageRetries(NSDictionary *current) {
    for (UIViewController *controller in WuqinShellXSettingsNamesVisibleLists.allObjects) {
        if (!wuqin_shellxsettingsnames_pageIsVisible(controller)) continue;
        NSDictionary *baseline = objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineNamesKey);
        BOOL valid = [objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineValidKey) boolValue];
        if (wuqin_shellxsettingsnames_snapshotConfirmsTrackedNameChange(current, baseline, valid))
            objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesRequestGenerationKey,
                                     @(++WuqinShellXSettingsNamesAppearance), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIViewController *controller in WuqinShellXSettingsNamesVisibleMenus.allObjects) {
        if (!wuqin_shellxsettingsnames_pageIsVisible(controller)) continue;
        NSDictionary *baseline = objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineNamesKey);
        BOOL valid = [objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineValidKey) boolValue];
        if (wuqin_shellxsettingsnames_snapshotConfirmsTrackedNameChange(current, baseline, valid))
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
        wuqin_shellxsettingsnames_snapshotConfirmsTrackedNameChange(current, baseline, baselineValid)) {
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
    // retries alive unless a valid snapshot proves a Hello action changed.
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
