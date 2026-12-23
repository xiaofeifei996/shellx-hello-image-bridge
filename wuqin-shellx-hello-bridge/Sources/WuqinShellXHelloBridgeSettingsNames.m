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

// Preferences reads the four current Hello slots and the SHELLX fallback snapshot,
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
static void (*WuqinShellXSettingsNamesMenuWillAppear)(id, SEL, BOOL);
static void (*WuqinShellXSettingsNamesMenuAppear)(id, SEL, BOOL);
static UITableViewCell *(*WuqinShellXSettingsNamesMenuCell)(id, SEL, UITableView *, NSIndexPath *);

// All three native plists are read-only and bounded. Never read them per cell.
static id wuqin_shellxsettingsnames_plist(NSString *path) {
#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
    path = jbroot(path);
#endif
    if (!path) return nil;
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return nil;
    struct stat info;
    if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode) || info.st_size <= 0 ||
        info.st_size > (off_t)WuqinShellXSettingsNamesMaxBytes) {
        close(fd);
        return nil;
    }
    NSFileHandle *file = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    NSData *data = [file readDataUpToLength:WuqinShellXSettingsNamesMaxBytes + 1 error:NULL];
    if (data.length != (NSUInteger)info.st_size) return nil;
    return [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
}

static NSString *wuqin_shellxsettingsnames_text(id value) {
    return [value isKindOfClass:NSString.class] && [value length] && [value length] <= 256 ? value : nil;
}

// Hello's configured slot can change before SHELLX republishes its plugin list.
static BOOL wuqin_shellxsettingsnames_read(NSDictionary<NSString *, NSString *> **output) {
    if (!output) return NO;
    *output = nil;
    id rows = wuqin_shellxsettingsnames_plist(WuqinShellXSettingsNamesSnapshot);
    id slots = wuqin_shellxsettingsnames_plist(@"/var/mobile/Library/Preferences/cn.zqbb.HelloKbAI.plist");
    if (![slots isKindOfClass:NSDictionary.class]) slots = nil;
    BOOL valid = [rows isKindOfClass:NSArray.class];
    if (!valid) rows = nil;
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
    NSUInteger slot = 0;
    for (NSString *identifier in wuqin_shellxsettingsnames_actions()) {
        NSString *key = [NSString stringWithFormat:@"wantSnapperAction%lu", (unsigned long)++slot];
        NSString *configured = wuqin_shellxsettingsnames_text(slots[key]);
        if (configured) {
            names[identifier] = configured;
            names[key] = configured; // source marker; not a display identifier
        }
    }
    if (!valid && !names.count) return NO;
    *output = [names copy];
    return YES;
}

static NSUserDefaults *WuqinShellXSettingsNamesState;
static NSString * const WuqinShellXSettingsNamesInitial = @"AreaInitialMenuConfig";
static NSString * const WuqinShellXSettingsNamesAction = @"AreaActionMenuConfig";

// Only the native rename-save path can supply this one-use check.
typedef BOOL (^WuqinShellXSettingsNamesResubmission)(NSString *scope, NSDictionary *savedRow);
static char WuqinShellXSettingsNamesResubmissionKey;

// An alias belongs to the Hello value observed when that alias was set.
// Once superseded it must not revive if Hello later cycles back to the old text.
// Keep only this bridge's per-row records, never write either native domain.
static NSDictionary *wuqin_shellxsettingsnames_resolve(NSDictionary *names, NSArray *items, NSString *scope,
                                                       WuqinShellXSettingsNamesResubmission resubmitted) {
    if (![items isKindOfClass:NSArray.class] || !scope || !names.count) return @{};
    if (!WuqinShellXSettingsNamesState)
        WuqinShellXSettingsNamesState = [[NSUserDefaults alloc] initWithSuiteName:@"com.wuqin.shellxhellobridge.aliasanchor"];
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSUInteger slot = 0;
    for (NSString *identifier in wuqin_shellxsettingsnames_actions()) {
        NSString *slotKey = [NSString stringWithFormat:@"wantSnapperAction%lu", (unsigned long)++slot];
        NSString *hello = names[identifier];
        if (!hello) continue;
        NSString *rowID = [@"plugin_" stringByAppendingString:identifier];
        NSDictionary *match = nil;
        BOOL duplicate = NO;
        for (id row in items) {
            if (![row isKindOfClass:NSDictionary.class] || ![rowID isEqual:row[@"id"]]) continue;
            if (match) { duplicate = YES; break; }
            match = row;
        }
        if (duplicate) continue;
        NSString *key = [scope stringByAppendingString:identifier];
        NSDictionary *old = [WuqinShellXSettingsNamesState dictionaryForKey:key];
        NSString *alias = wuqin_shellxsettingsnames_text(match[@"customName"]);
        if (!alias) {
            if (old) [WuqinShellXSettingsNamesState removeObjectForKey:key];
            result[rowID] = hello;
            continue;
        }
        // An explicit resubmission starts a fresh anchor even if the text is identical.
        BOOL sameAlias = [alias isEqual:old[@"alias"]] && !(resubmitted && resubmitted(scope, match));
        if (sameAlias && old[@"direct"] && !names[slotKey] && old[@"anchor"]) {
            result[rowID] = alias;
            continue;
        }
        BOOL retired = sameAlias && ![hello isEqual:old[@"anchor"]];
        if (!sameAlias || (retired && old[@"anchor"]) || (!retired && names[slotKey] && !old[@"direct"])) {
            NSDictionary *record = retired ? @{@"alias":alias} :
                (names[slotKey] ? @{@"alias":alias, @"anchor":hello, @"direct":@YES} : @{@"alias":alias, @"anchor":hello});
            [WuqinShellXSettingsNamesState setObject:record forKey:key];
        }
        result[rowID] = retired ? hello : alias;
    }
    return result;
}

NSArray<NSDictionary *> *wuqin_shellxsettingsnames_bars(void) {
    NSDictionary *names = nil;
    if (!wuqin_shellxsettingsnames_read(&names) || !names.count) return nil;
    id prefs = wuqin_shellxsettingsnames_plist(@"/var/mobile/Library/Preferences/com.iosdump.screenshotshell.plist");
    if (![prefs isKindOfClass:NSDictionary.class]) return nil;
    NSMutableArray *bars = [NSMutableArray array];
    for (NSString *key in @[WuqinShellXSettingsNamesInitial, WuqinShellXSettingsNamesAction]) {
        NSArray *items = prefs[key] ?: @[];
        NSDictionary *titles = wuqin_shellxsettingsnames_resolve(names, items, key, nil);
        NSMutableDictionary *bar = [NSMutableDictionary dictionary];
        // Keep the native per-bar override even when it points to a text icon.
        // No second preferences read; the name resolver already rejects duplicates.
        for (NSString *rowID in titles) {
            BOOL checkIcon = NO;
            for (id item in items) {
                if (![item isKindOfClass:NSDictionary.class] || ![rowID isEqual:item[@"id"]]) continue;
                id file = item[@"customIconPath"], symbol = item[@"customSFSymbol"];
                checkIcon = (!file || [file isEqual:@""]) && (!symbol || [symbol isEqual:@""]);
                break;
            }
            bar[rowID] = @{@"title":titles[rowID], @"checkIcon":@(checkIcon)};
        }
        [bars addObject:bar];
    }
    return bars;
}

static void wuqin_shellxsettingsnames_title(id controller, UITableViewCell *cell, NSIndexPath *indexPath,
                                            NSDictionary *names, NSDictionary *previous) {
    if (!cell || !indexPath || (!names.count && !previous.count)) return;
    NSArray *items = ((id (*)(id, SEL))objc_msgSend)(controller, NSSelectorFromString(@"items"));
    if (![items isKindOfClass:[NSArray class]]) return;
    NSInteger index = ((NSInteger (*)(id, SEL, id))objc_msgSend)(controller, NSSelectorFromString(@"ss_flatIndex:"), indexPath);
    if (index < 0 || (NSUInteger)index >= items.count) return;
    id item = items[(NSUInteger)index];
    if (![item isKindOfClass:NSDictionary.class]) return;
    NSString *rowID = item[@"id"];
    if (![rowID isKindOfClass:NSString.class]) return;
    NSString *name = names[rowID];
    if (!name && previous[rowID]) name = wuqin_shellxsettingsnames_text(item[@"customName"]) ?: item[@"name"];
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

static NSString *wuqin_shellxsettingsnames_scope(id controller) {
    for (NSString *flag in @[@"isFloatMenu", @"isEditorMenu", @"isMarkMenu"])
        if (((BOOL (*)(id, SEL))objc_msgSend)(controller, NSSelectorFromString(flag))) return nil;
    return ((BOOL (*)(id, SEL))objc_msgSend)(controller, NSSelectorFromString(@"isActionMenu")) ?
        WuqinShellXSettingsNamesAction : WuqinShellXSettingsNamesInitial;
}

// SHELLX 11.3 sets pendingEditItemId before presenting the sheet. Both the
// sheet and rename prompt use customName ?: name, even for a retired alias.
// Use the same per-page display name as the cell; never edit the native row.
static void wuqin_shellxsettingsnames_dialog(id controller, UIAlertController *alert) {
    BOOL sheet = alert.preferredStyle == UIAlertControllerStyleActionSheet && [alert.title isEqual:@"自定义"];
    BOOL rename = alert.preferredStyle == UIAlertControllerStyleAlert && [alert.title isEqual:@"重命名"];
    if (!sheet && !rename) return;
    NSString *scope = wuqin_shellxsettingsnames_scope(controller);
    if (!scope) return;
    NSString *rowID = ((id (*)(id, SEL))objc_msgSend)(controller, NSSelectorFromString(@"pendingEditItemId"));
    if (![rowID isKindOfClass:NSString.class]) return;
    NSDictionary *names = objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesPageNamesKey);
    NSString *display = names[rowID];
    if (!display.length) return;
    NSArray *items = ((id (*)(id, SEL))objc_msgSend)(controller, NSSelectorFromString(@"items"));
    if (![items isKindOfClass:NSArray.class]) return;
    NSDictionary *match = nil;
    for (id row in items) {
        if (![row isKindOfClass:NSDictionary.class] || ![rowID isEqual:row[@"id"]]) continue;
        if (match) return;
        match = row;
    }
    NSString *native = match[@"customName"] ?: match[@"name"];
    if (![native isKindOfClass:NSString.class] || [native isEqual:display]) return;
    if (sheet) {
        if ([alert.message isEqual:[@"当前: " stringByAppendingString:native]])
            alert.message = [@"当前: " stringByAppendingString:display];
    } else if (alert.textFields.count == 1) {
        UITextField *field = alert.textFields.firstObject;
        if (![field.text isEqual:native]) return;
        field.text = display;
        if (!wuqin_shellxsettingsnames_text(match[@"customName"])) return;
        // 11.3 confirms by replacing the row with a mutable copy, setting
        // customName, then saving. Re-entering the same alias makes an equal
        // but distinct row. A reorder keeps the row; an icon edit changes it.
        // The native callback still owns the input even after UIKit dismissal.
        __weak UITextField *input = field;
        WuqinShellXSettingsNamesResubmission check = ^BOOL(NSString *savedScope, NSDictionary *savedRow) {
            return [scope isEqual:savedScope] && savedRow != match &&
                [savedRow isEqualToDictionary:match] && [input.text isEqual:native];
        };
        objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesResubmissionKey, check, OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
}

static void (*WuqinShellXSettingsNamesPresent)(id, SEL, UIViewController *, BOOL, void (^)(void));
static void wuqin_shellxsettingsnames_present(id self, SEL cmd, UIViewController *view, BOOL animated,
                                               void (^completion)(void)) {
    if ([NSThread isMainThread] && object_getClass(self) == WuqinShellXSettingsNamesMenuClass) {
        // A new presentation supersedes any cancelled prompt on this page.
        objc_setAssociatedObject(self, &WuqinShellXSettingsNamesResubmissionKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        if ([view isKindOfClass:UIAlertController.class])
            wuqin_shellxsettingsnames_dialog(self, (UIAlertController *)view);
    }
    WuqinShellXSettingsNamesPresent(self, cmd, view, animated, completion);
}

static void wuqin_shellxsettingsnames_applyMenuNamesForScope(UIViewController *controller, NSDictionary *names, NSString *scope) {
    NSArray *items = ((id (*)(id, SEL))objc_msgSend)(controller, NSSelectorFromString(@"items"));
    if (![items isKindOfClass:NSArray.class] || !items.count) return;
    NSDictionary *previous = objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesPageNamesKey);
    names = wuqin_shellxsettingsnames_resolve(names, items, scope, nil);
    objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesPageNamesKey,
                             names, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UITableView *table = ((id (*)(id, SEL))objc_msgSend)(controller, @selector(tableView));
    if (![table isKindOfClass:[UITableView class]]) return;
    // Change only existing labels, preserving native items, aliases and editing state.
    for (UITableViewCell *cell in table.visibleCells)
        wuqin_shellxsettingsnames_title(controller, cell, [table indexPathForCell:cell], names, previous);
}

// Asynchronous refreshes still require an unobscured, on-screen page.
static void wuqin_shellxsettingsnames_applyMenuNames(UIViewController *controller, NSDictionary *names) {
    if (![names isKindOfClass:NSDictionary.class] || !wuqin_shellxsettingsnames_pageIsVisible(controller) ||
        object_getClass(controller) != WuqinShellXSettingsNamesMenuClass) return;
    NSString *scope = wuqin_shellxsettingsnames_scope(controller);
    if (scope) wuqin_shellxsettingsnames_applyMenuNamesForScope(controller, names, scope);
}

// The incoming page need not have a window yet. Read once, never on cell
// creation. On foreground return this is called only for visible menus.
static void wuqin_shellxsettingsnames_prepareMenu(UIViewController *controller) {
    if (object_getClass(controller) != WuqinShellXSettingsNamesMenuClass || !controller.isViewLoaded) return;
    NSString *scope = wuqin_shellxsettingsnames_scope(controller);
    NSDictionary *names = nil;
    if (scope && wuqin_shellxsettingsnames_read(&names))
        wuqin_shellxsettingsnames_applyMenuNamesForScope(controller, names, scope);
}

// 11.3 sets items before attaching the table data source in viewDidLoad.
// Seed the page before native viewWillAppear can build any further cells.
static void wuqin_shellxsettingsnames_menuWillAppear(id self, SEL cmd, BOOL animated) {
    if ([NSThread isMainThread]) wuqin_shellxsettingsnames_prepareMenu(self);
    WuqinShellXSettingsNamesMenuWillAppear(self, cmd, animated);
}

// SHELLX 11.3 updates items, calls saveConfig, then reloads the table while
// its alert can still be presented. Capture the alias *now*, not on next visit.
static void (*WuqinShellXSettingsNamesSave)(id, SEL);
static void wuqin_shellxsettingsnames_save(id self, SEL cmd) {
    WuqinShellXSettingsNamesSave(self, cmd);
    if (![NSThread isMainThread] || object_getClass(self) != WuqinShellXSettingsNamesMenuClass) return;
    WuqinShellXSettingsNamesResubmission check = objc_getAssociatedObject(self, &WuqinShellXSettingsNamesResubmissionKey);
    if (check) objc_setAssociatedObject(self, &WuqinShellXSettingsNamesResubmissionKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    NSString *scope = wuqin_shellxsettingsnames_scope(self);
    NSDictionary *names = nil;
    if (!scope || !wuqin_shellxsettingsnames_read(&names)) return;
    NSArray *items = ((id (*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"items"));
    objc_setAssociatedObject(self, &WuqinShellXSettingsNamesPageNamesKey,
        wuqin_shellxsettingsnames_resolve(names, items, scope, check), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
    // retries alive unless a valid read proves a slot changed.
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
    if (!WuqinShellXSettingsNamesMenuAppear || !WuqinShellXSettingsNamesSave ||
        !WuqinShellXSettingsNamesMenuCell) {
        Class cls = NSClassFromString(@"SSMenuOrderController");
        SEL cell = @selector(tableView:cellForRowAtIndexPath:);
        SEL save = NSSelectorFromString(@"saveConfig");
        for (NSString *flag in @[@"isActionMenu", @"isFloatMenu", @"isEditorMenu", @"isMarkMenu"])
            if (!wuqin_shellxsettingsnames_signature(cls, NSSelectorFromString(flag), @encode(BOOL), 2, NULL, NULL)) return NO;
        if (wuqin_shellxsettingsnames_signature(cls, appear, "v", 3, @encode(BOOL), NULL) &&
            wuqin_shellxsettingsnames_signature(cls, save, "v", 2, NULL, NULL) &&
            wuqin_shellxsettingsnames_signature(cls, cell, "@", 4, "@", "@") &&
            wuqin_shellxsettingsnames_signature(cls, @selector(tableView), "@", 2, NULL, NULL) &&
            wuqin_shellxsettingsnames_signature(cls, NSSelectorFromString(@"items"), "@", 2, NULL, NULL) &&
            wuqin_shellxsettingsnames_signature(cls, NSSelectorFromString(@"ss_flatIndex:"), @encode(NSInteger), 3, "@", NULL)) {
            WuqinShellXSettingsNamesMenuClass = cls;
            if (!WuqinShellXSettingsNamesSave)
                MSHookMessageEx(cls, save, (IMP)wuqin_shellxsettingsnames_save, (IMP *)&WuqinShellXSettingsNamesSave);
            if (!WuqinShellXSettingsNamesMenuCell)
                MSHookMessageEx(cls, cell, (IMP)wuqin_shellxsettingsnames_cell, (IMP *)&WuqinShellXSettingsNamesMenuCell);
            if (WuqinShellXSettingsNamesMenuCell && !WuqinShellXSettingsNamesMenuAppear)
                MSHookMessageEx(cls, appear, (IMP)wuqin_shellxsettingsnames_menuAppear, (IMP *)&WuqinShellXSettingsNamesMenuAppear);
            // Keep did-appear fallback if the optional earlier callback is incompatible.
            SEL will = @selector(viewWillAppear:);
            if (WuqinShellXSettingsNamesMenuAppear && !WuqinShellXSettingsNamesMenuWillAppear &&
                wuqin_shellxsettingsnames_signature(cls, will, "v", 3, @encode(BOOL), NULL))
                MSHookMessageEx(cls, will, (IMP)wuqin_shellxsettingsnames_menuWillAppear, (IMP *)&WuqinShellXSettingsNamesMenuWillAppear);
            // Optional, class-local presentation hook. Never hook UIViewController itself.
            SEL present = @selector(presentViewController:animated:completion:);
            Method ui = class_getInstanceMethod(UIViewController.class, present);
            Method menu = class_getInstanceMethod(cls, present);
            if (WuqinShellXSettingsNamesMenuAppear && !WuqinShellXSettingsNamesPresent &&
                wuqin_shellxsettingsnames_signature(cls, NSSelectorFromString(@"pendingEditItemId"), "@", 2, NULL, NULL) &&
                ui && menu && !strcmp(method_getTypeEncoding(ui), method_getTypeEncoding(menu)))
                MSHookMessageEx(cls, present, (IMP)wuqin_shellxsettingsnames_present, (IMP *)&WuqinShellXSettingsNamesPresent);
        }
    }
    return WuqinShellXSettingsNamesListAppear && WuqinShellXSettingsNamesMenuAppear &&
        WuqinShellXSettingsNamesSave && WuqinShellXSettingsNamesMenuCell;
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

BOOL wuqin_shellxhellobridge_installSettingsNames(void) {
    if (![NSThread isMainThread] || ![[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.Preferences"]) return NO;
    wuqin_shellxsettingsnames_registerCompletion();
    static id foregroundObserver;
    if (!foregroundObserver)
        foregroundObserver = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationWillEnterForegroundNotification
            object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
                for (UIViewController *menu in WuqinShellXSettingsNamesVisibleMenus.allObjects)
                    if (wuqin_shellxsettingsnames_pageIsVisible(menu)) wuqin_shellxsettingsnames_prepareMenu(menu);
            }];
    static id activeObserver;
    if (!activeObserver)
        activeObserver = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
            object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
                for (UIViewController *menu in WuqinShellXSettingsNamesVisibleMenus.allObjects) {
                    if (!wuqin_shellxsettingsnames_pageIsVisible(menu)) continue;
                    wuqin_shellxsettingsnames_metadataCompleted(0);
                    break;
                }
            }];
    BOOL ready = wuqin_shellxsettingsnames_tryInstall() &&
        WuqinShellXSettingsNamesCompletionRegistered && foregroundObserver && activeObserver;
    if (ready) {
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
    return ready;
}
