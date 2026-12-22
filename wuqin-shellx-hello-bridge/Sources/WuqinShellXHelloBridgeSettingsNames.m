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
static NSString * const WuqinShellXSettingsNamesAliasPreference = @"/var/mobile/Library/Preferences/com.iosdump.screenshotshell.plist";
static NSString * const WuqinShellXSettingsNamesStateDomain = @"com.wuqin.shellxhellobridge.namestate";
// The Preferences action-menu page and SpringBoard's action menu now share
// this single record instead of keeping separate "prefs-menu" and
// "springboard-action" copies that could disagree.
static NSString * const WuqinShellXSettingsNamesSharedScope = @"action-menu";

NSString *wuqin_shellxsettingsnames_sharedScope(void) {
    return WuqinShellXSettingsNamesSharedScope;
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

static NSString *wuqin_shellxsettingsnames_rooted(NSString *absolute) {
#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
    return jbroot(absolute);
#else
    return absolute;
#endif
}

// Bounded, read-only plist read for the native preference files and our own
// tiny state record. Never follows symlinks and never writes.
static id wuqin_shellxsettingsnames_read_plist(NSString *path, NSUInteger limit) {
    if (!path.length) return nil;
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return nil;
    struct stat info;
    if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode) || info.st_size <= 0 ||
        info.st_size > (off_t)limit) {
        close(fd);
        return nil;
    }
    NSFileHandle *file = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    NSData *data = [file readDataUpToLength:limit + 1 error:NULL];
    if (data.length != (NSUInteger)info.st_size) return nil;
    return [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
}

static NSArray<NSString *> *wuqin_shellxsettingsnames_actions(void) {
    return @[
        @"cn.zqbb.snapper3.plugin.ai.action.1",
        @"cn.zqbb.snapper3.plugin.ai.action.2",
        @"cn.zqbb.snapper3.plugin.ai.action.3",
        @"cn.zqbb.snapper3.plugin.ai.action.4",
    ];
}

// Read only the requested native menu. NO means unavailable or malformed; YES
// with an empty dictionary is a valid configuration with no custom aliases.
BOOL wuqin_shellxsettingsnames_aliases(NSString *scope,
                                       NSDictionary<NSString *, NSString *> **output) {
    if (!output) return NO;
    *output = nil;
    NSString *key = nil;
    if ([scope isEqualToString:@"springboard-action"]) key = @"AreaActionMenuConfig";
    else if ([scope isEqualToString:@"springboard-initial"]) key = @"AreaInitialMenuConfig";
    if (!key) return NO;
    id root = wuqin_shellxsettingsnames_read_plist(
        wuqin_shellxsettingsnames_rooted(WuqinShellXSettingsNamesAliasPreference),
        WuqinShellXSettingsNamesMaxBytes);
    if (![root isKindOfClass:[NSDictionary class]]) return NO;
    id rows = root[key];
    // SHELLX's restore-defaults removes the whole menu key instead of writing
    // an empty alias array. A missing key is therefore a valid "no aliases"
    // configuration and must clear the old display; only a malformed value or
    // an unreadable plist means "temporarily unavailable".
    if (!rows) { *output = @{}; return YES; }
    if (![rows isKindOfClass:[NSArray class]]) return NO;
    NSMutableDictionary *aliases = [NSMutableDictionary dictionary];
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableSet *duplicates = [NSMutableSet set];
    for (id row in rows) {
        if (![row isKindOfClass:[NSDictionary class]]) continue;
        NSString *identifier = WuqinHelloRowIdentifier(row[@"id"]);
        if (!identifier) continue;
        if ([seen containsObject:identifier]) {
            [duplicates addObject:identifier];
            [aliases removeObjectForKey:identifier];
            continue;
        }
        [seen addObject:identifier];
        id custom = row[@"customName"];
        if ([custom isKindOfClass:[NSString class]] && [custom length] > 0 && [custom length] <= 256)
            aliases[identifier] = custom;
    }
    for (NSString *identifier in duplicates) [aliases removeObjectForKey:identifier];
    *output = [aliases copy];
    return YES;
}

// The state lives in one preferences domain, one key per page. cfprefsd owns
// the file where SpringBoard and Preferences can both reach it; no other
// preference key is ever touched.
static NSDictionary *wuqin_shellxsettingsnames_read_state(NSString *scope) {
    CFStringRef domain = (__bridge CFStringRef)WuqinShellXSettingsNamesStateDomain;
    (void)CFPreferencesAppSynchronize(domain);
    id value = (__bridge_transfer id)CFPreferencesCopyAppValue((__bridge CFStringRef)scope, domain);
    if ([value isKindOfClass:[NSDictionary class]]) return value;
    // Upgrade path from 1.0.0-34 and earlier: adopt the first legacy per-page
    // record (Preferences first) until the shared record has been written.
    if ([scope isEqualToString:WuqinShellXSettingsNamesSharedScope]) {
        for (NSString *legacy in @[@"prefs-menu", @"springboard-action"]) {
            id old = (__bridge_transfer id)CFPreferencesCopyAppValue((__bridge CFStringRef)legacy, domain);
            if ([old isKindOfClass:[NSDictionary class]]) return old;
        }
    }
    return @{};
}

static void wuqin_shellxsettingsnames_write_state(NSDictionary *records, NSString *scope) {
    CFStringRef domain = (__bridge CFStringRef)WuqinShellXSettingsNamesStateDomain;
    CFStringRef key = (__bridge CFStringRef)scope;
    CFPreferencesSetAppValue(key, (__bridge CFPropertyListRef)(records ?: @{}), domain);
    (void)CFPreferencesAppSynchronize(domain);
}

static NSString *wuqin_shellxsettingsnames_text(id value) {
    return [value isKindOfClass:[NSString class]] && [value length] ? value : nil;
}

// One rule for all four Hello actions, tracked action by action across both
// SHELLX menus. The alias whose source changed most recently wins and is shown
// in both bars and both settings pages. A clear or restore-defaults deletes the
// menu key, which is a valid empty value and falls back to Hello's current name.
// When both alias sources changed between observations, the action menu is the
// stable tie-break unless only the initial menu has a new non-empty alias.
NSDictionary<NSString *, NSString *> *wuqin_shellxsettingsnames_resolve(
    NSDictionary<NSString *, NSString *> *hello,
    NSDictionary<NSString *, NSString *> *initialAliases,
    BOOL initialAvailable,
    NSDictionary<NSString *, NSString *> *actionAliases,
    BOOL actionAvailable,
    NSString *scope) {
    if (![scope isKindOfClass:[NSString class]] || !scope.length)
        return [hello isKindOfClass:[NSDictionary class]] ? hello : @{};
    if (![hello isKindOfClass:[NSDictionary class]]) hello = @{};
    if (![initialAliases isKindOfClass:[NSDictionary class]]) initialAliases = @{};
    if (![actionAliases isKindOfClass:[NSDictionary class]]) actionAliases = @{};
    NSMutableDictionary *records = [NSMutableDictionary dictionaryWithDictionary:
        wuqin_shellxsettingsnames_read_state(scope)];
    NSMutableDictionary *display = [NSMutableDictionary dictionary];
    BOOL changed = NO;
    for (NSString *identifier in wuqin_shellxsettingsnames_actions()) {
        NSString *h = wuqin_shellxsettingsnames_text(hello[identifier]);
        NSDictionary *record = [records[identifier] isKindOfClass:[NSDictionary class]] ? records[identifier] : nil;
        NSString *previousHello = record ? wuqin_shellxsettingsnames_text(record[@"hello"]) : nil;
        // 1.0.0-36 stored only {hello, alias, winner}. Preserve its visible
        // action alias once, then start tracking both menu sources.
        BOOL legacy = record && !record[@"initial"] && !record[@"action"];
        NSString *previousInitial = record ? wuqin_shellxsettingsnames_text(record[@"initial"]) : nil;
        NSString *previousAction = record ? wuqin_shellxsettingsnames_text(record[@"action"]) : nil;
        NSString *legacyWinner = record ? wuqin_shellxsettingsnames_text(record[@"winner"]) : nil;
        if (legacy) {
            previousAction = wuqin_shellxsettingsnames_text(record[@"alias"]);
            if (!legacyWinner.length || [legacyWinner isEqualToString:@"alias"]) legacyWinner = @"action";
        }
        NSString *winner = [legacyWinner isEqualToString:@"initial"] ? @"initial" :
                           [legacyWinner isEqualToString:@"hello"] ? @"hello" :
                           [legacyWinner isEqualToString:@"action"] ? @"action" : nil;
        // An unavailable plist is not an empty alias. With no known good record,
        // use Hello temporarily but leave this action untracked until a valid read.
        if (!initialAvailable && !actionAvailable && !record) {
            if (h) display[identifier] = h;
            continue;
        }
        NSString *i = initialAvailable ? wuqin_shellxsettingsnames_text(initialAliases[identifier]) : previousInitial;
        NSString *a = actionAvailable ? wuqin_shellxsettingsnames_text(actionAliases[identifier]) : previousAction;
        if (initialAvailable && actionAvailable && !h && !i && !a) {
            if (record) { [records removeObjectForKey:identifier]; changed = YES; }
            continue;
        }
        BOOL helloChanged = previousHello && h && ![previousHello isEqualToString:h];
        // A legacy record has no stored initial/action pair; do not treat its
        // first new observation as an edit, otherwise upgrading could rename
        // every action even though the user changed nothing.
        BOOL initialChanged = initialAvailable && record && !legacy &&
            ![(previousInitial ?: @"") isEqualToString:(i ?: @"")];
        BOOL actionChanged = actionAvailable && record && !legacy &&
            ![(previousAction ?: @"") isEqualToString:(a ?: @"")];
        if (!record) {
            winner = a ? @"action" : (i ? @"initial" : @"hello");
        } else if (helloChanged) {
            // Hello and an alias edit in the same observation: snapshot data
            // cannot prove chronology, so keep the compatibility tie-break.
            winner = @"hello";
        } else if (actionChanged && initialChanged) {
            winner = a ? @"action" : (i ? @"initial" : @"action");
        } else if (actionChanged) {
            winner = @"action";
        } else if (initialChanged) {
            winner = @"initial";
        } else if (!winner) {
            winner = a ? @"action" : (i ? @"initial" : @"hello");
        }
        NSString *chosen = nil;
        if ([winner isEqualToString:@"action"]) chosen = a;
        else if ([winner isEqualToString:@"initial"]) chosen = i;
        NSString *shown = nil;
        if (chosen.length) shown = chosen;
        // Clearing or restoring the winning menu falls back to the other
        // menu's still-configured alias before Hello's own name, so the other
        // menu returns to what it showed before the reset.
        else if ([winner isEqualToString:@"action"]) shown = i.length ? i : (h ?: (a.length ? a : nil));
        else if ([winner isEqualToString:@"initial"]) shown = a.length ? a : (h ?: (i.length ? i : nil));
        else shown = h ?: (a.length ? a : (i.length ? i : nil));
        if (shown) display[identifier] = shown;
        NSDictionary *fresh = @{
            @"hello": h ?: (previousHello ?: @""),
            @"initial": i ?: @"",
            @"action": a ?: @"",
            @"winner": winner ?: @"hello",
        };
        if (![record isEqualToDictionary:fresh]) { records[identifier] = fresh; changed = YES; }
    }
    if (changed) wuqin_shellxsettingsnames_write_state(records, scope);
    return [display copy];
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
    NSString *name = names[identifier];
    if (!name && previous[identifier]) {
        id nativeName = item[@"customName"];
        if (![nativeName isKindOfClass:[NSString class]] || ![nativeName length]) nativeName = item[@"name"];
        if ([nativeName isKindOfClass:[NSString class]]) name = nativeName;
    }
    if ([name isKindOfClass:[NSString class]] && ![cell.textLabel.text isEqualToString:name]) cell.textLabel.text = name;
}


// Aliases shown on one SHELLX settings page, taken from its own row items.
// nil means the page has no usable item array; an empty dictionary is a valid
// page with no custom names and must be allowed to clear that menu's aliases.
static NSDictionary<NSString *, NSString *> *wuqin_shellxsettingsnames_pageAliases(id controller) {
    NSArray *items = ((id (*)(id, SEL))objc_msgSend)(controller, NSSelectorFromString(@"items"));
    if (![items isKindOfClass:[NSArray class]]) return nil;
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    NSMutableSet *duplicates = [NSMutableSet set];
    for (id item in items) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSString *identifier = WuqinHelloRowIdentifier(item[@"id"]);
        if (!identifier) continue;
        if ([duplicates containsObject:identifier]) continue;
        if (found[identifier]) { [duplicates addObject:identifier]; [found removeObjectForKey:identifier]; continue; }
        id custom = item[@"customName"];
        if ([custom isKindOfClass:[NSString class]] && [custom length] > 0 && [custom length] <= 256)
            found[identifier] = custom;
    }
    return [found copy];
}

static Class WuqinShellXSettingsNamesListClass;
static Class WuqinShellXSettingsNamesMenuClass;
static char WuqinShellXSettingsNamesPageNamesKey;
static char WuqinShellXSettingsNamesLastAliasesKey;
static void (*WuqinShellXSettingsNamesMenuReloadSpecifiers)(id, SEL);
static BOOL wuqin_shellxsettingsnames_signature(Class cls, SEL selector, const char *result,
                                                unsigned count, const char *first, const char *second);

static BOOL wuqin_shellxsettingsnames_menuFlag(id controller, NSString *getter, BOOL *value) {
    SEL selector = NSSelectorFromString(getter);
    Class cls = controller ? object_getClass(controller) : Nil;
    if (!value || !cls || !class_getInstanceMethod(cls, selector) ||
        !wuqin_shellxsettingsnames_signature(cls, selector, @encode(BOOL), 2, NULL, NULL)) return NO;
    *value = ((BOOL (*)(id, SEL))objc_msgSend)(controller, selector);
    return YES;
}

// The four SHELLX menu pages share SSMenuOrderController. Only the page with
// all four menu flags false is the initial bottom-bar page; the float, editor
// and mark pages must never overwrite AreaInitialMenuConfig's alias values.
static BOOL wuqin_shellxsettingsnames_isInitialMenuPage(id controller) {
    BOOL action = NO, floatMenu = NO, editorMenu = NO, markMenu = NO;
    if (!wuqin_shellxsettingsnames_menuFlag(controller, @"isActionMenu", &action) ||
        !wuqin_shellxsettingsnames_menuFlag(controller, @"isFloatMenu", &floatMenu) ||
        !wuqin_shellxsettingsnames_menuFlag(controller, @"isEditorMenu", &editorMenu) ||
        !wuqin_shellxsettingsnames_menuFlag(controller, @"isMarkMenu", &markMenu)) return NO;
    return !action && !floatMenu && !editorMenu && !markMenu;
}

static BOOL wuqin_shellxsettingsnames_isActionMenuPage(id controller) {
    BOOL action = NO;
    return wuqin_shellxsettingsnames_menuFlag(controller, @"isActionMenu", &action) && action;
}

// Read both SHELLX menu configurations, then overlay the page's live items on
// its own source so an edit is visible before the app has navigated away.
// Other menu pages (float, editor, mark) never overlay either Hello source.
static NSDictionary *wuqin_shellxsettingsnames_menuDisplay(NSDictionary *hello, id controller) {
    NSDictionary *initialAliases = nil;
    NSDictionary *actionAliases = nil;
    BOOL initialAvailable = wuqin_shellxsettingsnames_aliases(@"springboard-initial", &initialAliases);
    BOOL actionAvailable = wuqin_shellxsettingsnames_aliases(@"springboard-action", &actionAliases);
    NSDictionary *pageAliases = wuqin_shellxsettingsnames_pageAliases(controller);
    if ([pageAliases isKindOfClass:[NSDictionary class]]) {
        if (wuqin_shellxsettingsnames_isInitialMenuPage(controller)) {
            initialAliases = pageAliases;
            initialAvailable = YES;
        } else if (wuqin_shellxsettingsnames_isActionMenuPage(controller)) {
            actionAliases = pageAliases;
            actionAvailable = YES;
        }
    }
    return wuqin_shellxsettingsnames_resolve(hello, initialAliases, initialAvailable,
                                             actionAliases, actionAvailable,
                                             WuqinShellXSettingsNamesSharedScope);
}

// Called on every cell build and after a native reload of either menu page.
// If SHELLX edited a row's alias, its `items` array now differs from the
// aliases seen at page appearance, so re-read both menu sources and re-resolve
// immediately instead of reusing the stale display map cached at viewDidAppear.
static NSDictionary *wuqin_shellxsettingsnames_displayForMenu(id controller) {
    NSDictionary *shown = objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesPageNamesKey);
    NSDictionary *hello = objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineNamesKey);
    BOOL valid = [objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesBaselineValidKey) boolValue];
    if (!valid || ![hello isKindOfClass:[NSDictionary class]]) return shown;
    NSDictionary *aliases = wuqin_shellxsettingsnames_pageAliases(controller);
    if (![aliases isKindOfClass:[NSDictionary class]]) return shown;
    NSDictionary *lastAliases = objc_getAssociatedObject(controller, &WuqinShellXSettingsNamesLastAliasesKey);
    if ([shown isKindOfClass:[NSDictionary class]] && [lastAliases isKindOfClass:[NSDictionary class]] &&
        [lastAliases isEqualToDictionary:aliases]) return shown;
    NSDictionary *display = wuqin_shellxsettingsnames_menuDisplay(hello, controller);
    objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesPageNamesKey,
                             display, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesLastAliasesKey,
                             aliases, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return display;
}

static UITableViewCell *wuqin_shellxsettingsnames_cell(id self, SEL cmd, UITableView *table, NSIndexPath *indexPath) {
    UITableViewCell *cell = WuqinShellXSettingsNamesMenuCell(self, cmd, table, indexPath);
    if ([NSThread isMainThread] && object_getClass(self) == WuqinShellXSettingsNamesMenuClass) {
        NSDictionary *names = wuqin_shellxsettingsnames_displayForMenu(self);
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
    objc_setAssociatedObject(controller, &WuqinShellXSettingsNamesLastAliasesKey,
                             wuqin_shellxsettingsnames_pageAliases(controller), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UITableView *table = ((id (*)(id, SEL))objc_msgSend)(controller, @selector(tableView));
    if (![table isKindOfClass:[UITableView class]]) return;
    // Change only existing labels, preserving native items, aliases and editing state.
    for (UITableViewCell *cell in table.visibleCells)
        wuqin_shellxsettingsnames_title(controller, cell, [table indexPathForCell:cell], names, previous);
}

// SHELLX rebuilds its own specifiers after an alias edit. Re-apply the freshly
// resolved names right after that reload so the current page updates in place
// without navigating back and re-entering.
static void wuqin_shellxsettingsnames_menuReloadSpecifiers(id self, SEL cmd) {
    WuqinShellXSettingsNamesMenuReloadSpecifiers(self, cmd);
    if (![NSThread isMainThread] || object_getClass(self) != WuqinShellXSettingsNamesMenuClass) return;
    NSDictionary *display = wuqin_shellxsettingsnames_displayForMenu(self);
    if ([display isKindOfClass:[NSDictionary class]])
        wuqin_shellxsettingsnames_applyMenuNames(self, display);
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
        NSDictionary *display = wuqin_shellxsettingsnames_menuDisplay(names, menu);
        NSDictionary *shown = objc_getAssociatedObject(menu, &WuqinShellXSettingsNamesPageNamesKey);
        if (baselineValid && !wuqin_shellxsettingsnames_snapshotChangedForPage(names, baseline, baselineValid) &&
            [display isEqualToDictionary:shown ?: @{}]) continue;
        wuqin_shellxsettingsnames_applyMenuNames(menu, display);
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
    if (baselineValid) wuqin_shellxsettingsnames_applyMenuNames(
        self, wuqin_shellxsettingsnames_menuDisplay(baseline, self));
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
            if (WuqinShellXSettingsNamesMenuCell) {
                SEL reload = NSSelectorFromString(@"reloadSpecifiers");
                if (!WuqinShellXSettingsNamesMenuReloadSpecifiers &&
                    wuqin_shellxsettingsnames_signature(cls, reload, "v", 2, NULL, NULL)) {
                    MSHookMessageEx(cls, reload, (IMP)wuqin_shellxsettingsnames_menuReloadSpecifiers,
                                    (IMP *)&WuqinShellXSettingsNamesMenuReloadSpecifiers);
                }
                MSHookMessageEx(cls, appear, (IMP)wuqin_shellxsettingsnames_menuAppear, (IMP *)&WuqinShellXSettingsNamesMenuAppear);
            }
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
