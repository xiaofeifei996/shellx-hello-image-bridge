// Host-only fixture: compile this translation unit, not separate adapter copies.
// Production .m files are included below without rewriting their implementation.
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>
#import <notify.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <pthread.h>

static unsigned Checks, Failures, HookCalls, Opens, SyncCalls, SharedCalls;
static unsigned ListAppears, MenuAppears, Reloads, CellCalls, OriginalReloads;
static NSString *Host, *Mode, *Snapshot, *AliasPath, *Directory;
static NSMutableArray<NSString *> *Events;
static NSMutableArray<NSDictionary *> *Jobs;
static NSMutableDictionary<NSNumber *, NSDictionary *> *Observers;
static NSMutableDictionary<NSString *, id> *PreferencesDomain;
static NSMutableDictionary<NSString *, NSMutableDictionary *> *StateDomain;
static double Clock;
static int NextToken;
static BOOL NilPath, NilManager, ThrowManager, NilCell;
static id NativeManager;
static NSTimeInterval FixtureUptime(id receiver, SEL command) {
    (void)receiver; (void)command; return Clock;
}

static void Check(BOOL value, const char *label) {
    Checks++;
    if (!value) { Failures++; fprintf(stderr, "FAIL %s\n", label); }
}
static void Event(NSString *value) { [Events addObject:value]; }
static void WuqinNamesFixtureEnqueue(dispatch_queue_t queue, double due, dispatch_block_t block) {
    Check(queue == dispatch_get_main_queue(), "adapter schedules only on main queue");
    [Jobs addObject:@{@"due": @(due), @"block": [block copy]}];
}
static void FixtureAsync(dispatch_queue_t queue, dispatch_block_t block) {
    WuqinNamesFixtureEnqueue(queue, Clock, block);
}
static dispatch_time_t FixtureTime(dispatch_time_t when, int64_t delta) {
    Check(when == DISPATCH_TIME_NOW, "relative scheduler uses DISPATCH_TIME_NOW");
    return (dispatch_time_t)((Clock * NSEC_PER_SEC) + delta + 1);
}
static void FixtureAfter(dispatch_time_t when, dispatch_queue_t queue, dispatch_block_t block) {
    WuqinNamesFixtureEnqueue(queue, ((double)when - 1) / NSEC_PER_SEC, block);
}
// Scheduler time is advanced explicitly by Advance(); production uptime is only used
// for the one-second SpringBoard throttle and is never polled by this fixture.
static void Advance(double seconds) {
    double target = Clock + seconds;
    NSUInteger steps = 0;
    while (YES) {
        NSUInteger best = NSNotFound;
        double due = target + 1;
        for (NSUInteger i = 0; i < Jobs.count; i++) {
            double time = [Jobs[i][@"due"] doubleValue];
            if (time <= target && (best == NSNotFound || time < due)) { best = i; due = time; }
        }
        if (best == NSNotFound) break;
        if (++steps > 1000) { Check(NO, "scheduler remains finite (no polling loop)"); [Jobs removeAllObjects]; break; }
        dispatch_block_t block = Jobs[best][@"block"];
        [Jobs removeObjectAtIndex:best];
        Clock = due;
        block();
    }
    Clock = target;
}

uint32_t notify_register_dispatch(const char *name, int *token, dispatch_queue_t queue,
                                  void (^handler)(int)) {
    NSString *key = [NSString stringWithUTF8String:name];
    Check(queue == dispatch_get_main_queue(), "notify handler registered on main queue");
    *token = ++NextToken;
    Observers[@(*token)] = @{@"name": key, @"handler": [handler copy]};
    Event([@"register:" stringByAppendingString:key]);
    return NOTIFY_STATUS_OK;
}
uint32_t notify_cancel(int token) { [Observers removeObjectForKey:@(token)]; return NOTIFY_STATUS_OK; }
uint32_t notify_post(const char *name) {
    NSString *key = [NSString stringWithUTF8String:name];
    Check(![key containsString:@"screenshot"], "metadata never posts screenshot notification");
    Event([@"post:" stringByAppendingString:key]);
    for (NSNumber *token in [Observers.allKeys copy]) {
        NSDictionary *entry = Observers[token];
        if ([entry[@"name"] isEqual:key]) {
            void (^handler)(int) = entry[@"handler"];
            int value = token.intValue;
            FixtureAsync(dispatch_get_main_queue(), ^{ if (Observers[@(value)]) handler(value); });
        }
    }
    return NOTIFY_STATUS_OK;
}
NSString *WuqinNamesFixtureRootedPath(NSString *path) {
    if ([path hasSuffix:@"shellx_plugins.plist"]) {
        Check([path hasSuffix:@".media/shellx_plugins.plist"], "snapshot path is native metadata only");
        return NilPath ? nil : Snapshot;
    }
    if ([path hasSuffix:@"com.iosdump.screenshotshell.plist"]) return AliasPath;
    Check(NO, "only native metadata and alias paths are touched");
    return nil;
}
static int FixtureOpen(const char *path, int flags, ...) {
    Opens++;
    Check((flags & O_ACCMODE) == O_RDONLY, "native plist opened read-only");
    Check((flags & O_NOFOLLOW) != 0, "native plist does not follow symlinks");
    return open(path, flags);
}
void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    Method method = class_getInstanceMethod(cls, selector);
    Check(method != NULL, "hook targets an existing runtime method");
    // Realistic substrate mock: do not mutate an inherited base method.
    IMP old = method_getImplementation(method);
    if (!class_addMethod(cls, selector, replacement, method_getTypeEncoding(method)))
        old = method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
    if (original) *original = old;
    HookCalls++;
}

// Test-only stand-ins for the tiny app-preference state shared by the two
// injected processes. Production SHELLX plist access remains read-only.
static Boolean FixtureStateSynchronize(CFStringRef domain) {
    return domain && StateDomain[(__bridge NSString *)domain] != nil;
}
static CFPropertyListRef FixtureStateCopy(CFStringRef key, CFStringRef domain) {
    NSString *d = domain ? (__bridge NSString *)domain : @"";
    NSString *k = key ? (__bridge NSString *)key : @"";
    id value = StateDomain[d][k];
    return value ? CFRetain((__bridge CFTypeRef)value) : NULL;
}
static void FixtureStateSet(CFStringRef key, CFPropertyListRef value, CFStringRef domain) {
    NSString *d = domain ? (__bridge NSString *)domain : @"";
    NSString *k = key ? (__bridge NSString *)key : @"";
    if (!StateDomain[d]) StateDomain[d] = [NSMutableDictionary dictionary];
    if (value) StateDomain[d][k] = (__bridge id)value;
    else [StateDomain[d] removeObjectForKey:k];
}

// Import system headers before these substitutions so only adapter calls are
// intercepted. In particular no real Darwin notification is ever emitted.
#define CFPreferencesAppSynchronize FixtureStateSynchronize
#define CFPreferencesCopyAppValue FixtureStateCopy
#define CFPreferencesSetAppValue FixtureStateSet
#define dispatch_async FixtureAsync
#define dispatch_after FixtureAfter
#define dispatch_time FixtureTime
#define CFAbsoluteTimeGetCurrent FixtureNow
#define open FixtureOpen
#include "../Sources/WuqinShellXHelloBridgeSettingsNames.m"
#include "../Sources/WuqinShellXHelloBridgeMenuRefresh.m"
#undef dispatch_async
#undef dispatch_after
#undef dispatch_time
#undef CFAbsoluteTimeGetCurrent
#undef open
#undef CFPreferencesAppSynchronize
#undef CFPreferencesCopyAppValue
#undef CFPreferencesSetAppValue

@implementation UILabel
@end
@implementation UIView
@end
@implementation UIControl
- (NSArray<NSString *> *)actionsForTarget:(id)target forControlEvent:(UIControlEvents)event {
    (void)target; (void)event;
    return self.fixtureAction ? @[self.fixtureAction] : @[];
}
@end
@implementation UINavigationController
@end
@implementation UIViewController
- (BOOL)isViewLoaded { return NO; }
- (UIView *)view { return nil; }
@end
@implementation UITableViewCell
- (instancetype)init { if ((self = [super init])) _textLabel = [UILabel new]; return self; }
@end
@implementation UITableView
- (instancetype)init { if ((self = [super init])) _visibleCells = @[]; return self; }
- (NSIndexPath *)indexPathForCell:(UITableViewCell *)cell {
    NSUInteger row = [self.visibleCells indexOfObjectIdenticalTo:cell];
    return row == NSNotFound ? nil : [NSIndexPath indexPathWithIndex:row];
}
@end

@interface FixturePage : UIViewController
@property(nonatomic, strong) UITableView *tableView;
@property(nonatomic, copy) NSArray *items;
@property(nonatomic, strong) NSMutableIndexSet *selection;
@property(nonatomic, strong) UIView *fixtureView;
@property(nonatomic) BOOL visible;
- (void)viewDidAppear:(BOOL)animated;
- (void)viewDidDisappear:(BOOL)animated;
- (void)reloadSpecifiers;
- (NSInteger)ss_flatIndex:(NSIndexPath *)path;
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path;
- (BOOL)isViewLoaded;
- (UIView *)view;
@end
@implementation FixturePage
- (instancetype)init {
    if ((self = [super init])) {
        _tableView = [UITableView new]; _items = @[];
        _selection = [NSMutableIndexSet indexSetWithIndex:2];
    }
    return self;
}
- (void)viewDidAppear:(BOOL)animated {
    (void)animated; self.visible = YES;
    if ([NSStringFromClass(self.class) isEqual:@"SSPluginsListController"]) { ListAppears++; Event(@"original-list"); }
    else { MenuAppears++; Event(@"original-menu"); }
}
- (void)viewDidDisappear:(BOOL)animated { (void)animated; self.visible = NO; }
- (void)reloadSpecifiers { Reloads++; Event(@"reload-list"); }
- (NSInteger)ss_flatIndex:(NSIndexPath *)path { return path.length ? (NSInteger)[path indexAtPosition:0] : -1; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    (void)table; CellCalls++;
    if (NilCell) return nil;
    UITableViewCell *cell = [UITableViewCell new];
    NSInteger row = [self ss_flatIndex:path];
    if (row >= 0 && (NSUInteger)row < self.items.count && [self.items[(NSUInteger)row] isKindOfClass:NSDictionary.class]) {
        NSDictionary *item = self.items[(NSUInteger)row];
        id custom = item[@"customName"];
        cell.textLabel.text = [custom isKindOfClass:NSString.class] ? custom : item[@"name"];
    }
    return cell;
}
- (BOOL)isViewLoaded { return YES; }
- (UIView *)view {
    if (!self.fixtureView) self.fixtureView = [UIView new];
    self.fixtureView.window = self.visible ? self : nil;
    return self.fixtureView;
}
@end

static NSString *FakeBundle(id self, SEL command) { (void)self; (void)command; return Host; }
static id Shared(id self, SEL command) {
    (void)self; (void)command; SharedCalls++;
    if (ThrowManager) @throw [NSException exceptionWithName:@"FixtureManager" reason:@"intentional" userInfo:nil];
    return NilManager ? nil : NativeManager;
}
static void Sync(id self, SEL command) { (void)self; (void)command; SyncCalls++; Event(@"native-sync"); }
@interface FixtureStack : NSObject
@property(nonatomic, copy) NSArray<UIControl *> *arrangedSubviews;
@end
@implementation FixtureStack
@end
@interface FixtureWindow : NSObject
@property(nonatomic, strong) FixtureStack *initialBottomBar;
@property(nonatomic, strong) FixtureStack *actionStack;
- (id)pluginForId:(NSString *)rowID;
@end
@implementation FixtureWindow
- (id)pluginForId:(NSString *)rowID { return rowID.length ? rowID : nil; }
@end
static FixtureStack *BuildButtons(FixtureWindow *window, NSString *key, NSString *action) {
    NSMutableArray *buttons = [NSMutableArray array];
    for (NSDictionary *entry in PreferencesDomain[key]) {
        if (![entry[@"enabled"] boolValue]) continue;
        UIControl *button = [UIControl new];
        button.fixtureAction = [window pluginForId:entry[@"id"]] ? action : @"other:";
        button.titleLabel = [UILabel new];
        // Native SHELLX starts with its own plugin title. The adapter must
        // replace Hello action titles from the separate alias plist below.
        NSString *identifier = WuqinHelloRowIdentifier(entry[@"id"]);
        button.titleLabel.text = identifier ? [@"native-" stringByAppendingString:identifier] : entry[@"customName"];
        [buttons addObject:button];
    }
    FixtureStack *stack = [FixtureStack new]; stack.arrangedSubviews = buttons;
    return stack;
}
static void NativeReload(id self, SEL command) {
    (void)command; OriginalReloads++; Event(@"native-area-reload");
    FixtureWindow *area = self;
    area.initialBottomBar = BuildButtons(area, @"AreaInitialMenuConfig", @"pluginInitBtnTapped:");
    area.actionStack = BuildButtons(area, @"AreaActionMenuConfig", @"pluginActionBtnTapped:");
}
static void RegisterManager(void) {
    Class cls = objc_allocateClassPair(NSObject.class, "SHELLXPluginManager", 0);
    Check(cls != Nil, "manager class allocated");
    class_addMethod(object_getClass(cls), @selector(sharedInstance), (IMP)Shared,
                    [Mode isEqual:@"bad-manager-shared-abi"] ? "i@:" : "@@:");
    class_addMethod(cls, NSSelectorFromString(@"syncPluginsToSettings"), (IMP)Sync,
                    [Mode isEqual:@"bad-manager-sync-abi"] ? "i@:" : "v@:");
    objc_registerClassPair(cls); NativeManager = [cls new];
    Class area = objc_allocateClassPair(FixtureWindow.class, "SSAreaCaptureWindow", 0);
    class_addMethod(area, NSSelectorFromString(@"reloadPluginsUI"), (IMP)NativeReload, "v@:");
    objc_registerClassPair(area);
}
static Class RegisterPage(const char *name, BOOL bad) {
    Class cls = objc_allocateClassPair(FixturePage.class, name, 0);
    if (bad) class_addMethod(cls, @selector(viewDidAppear:), (IMP)Sync, "i@:i");
    objc_registerClassPair(cls); return cls;
}
static void Appear(FixturePage *page) { [page viewDidAppear:YES]; }
static NSString *Hello(NSUInteger number) { return [NSString stringWithFormat:@"cn.zqbb.snapper3.plugin.ai.action.%lu", (unsigned long)number]; }
static NSDictionary *Row(NSUInteger number, id name) { return @{@"identifier": Hello(number), @"name": name}; }
static void Write(id value) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    Check(data != nil && [data writeToFile:Snapshot atomically:YES], "write temporary native snapshot");
}
static void Unlink(void) { unlink(Snapshot.fileSystemRepresentation); }
static NSUInteger EventCount(NSString *value) {
    NSUInteger count = 0; for (NSString *event in Events) if ([event isEqual:value]) count++; return count;
}
static BOOL OffMainReturned;
static void *OffMainEntry(void *ignored) {
    (void)ignored; wuqin_shellxhellobridge_installSettingsNames(); OffMainReturned = YES; return NULL;
}

static void ConfigureItems(FixturePage *page) {
    page.items = @[
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(1)], @"name": @"默认1", @"customName": @"旧一" },
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(2)], @"name": @"默认2", @"customName": @"旧二" },
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(3)], @"name": @"默认3", @"customName": @"旧三" },
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(4)], @"name": @"默认4", @"customName": @"旧四" },
        @{ @"id": @"unrelated", @"name": @"其他", @"customName": @"用户自定义" },
        @{ @"id": @"取字", @"name": @"取字" },
    ];
    NSMutableArray *cells = [NSMutableArray array];
    for (NSUInteger i = 0; i < page.items.count; i++)
        [cells addObject:[page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathWithIndex:i]]];
    page.tableView.visibleCells = cells;
}
static void ConfigureSnapshotValid(void) {
    Write(@[
        Row(1, @"一"), Row(2, @"二"), Row(3, @"三"), Row(4, @"四"),
        @{ @"identifier": Hello(5), @"name": @"越界" },
        @{ @"identifier": @"not-hello", @"name": @"外部" },
    ]);
}
static void ConfigureOldAliases(void) {
    NSMutableArray *actionRows = [NSMutableArray array];
    NSMutableArray *initialRows = [NSMutableArray array];
    for (NSUInteger i = 1; i <= 4; i++) {
        NSMutableDictionary *action = [@{ @"id": [@"plugin_" stringByAppendingString:Hello(i)],
                                          @"enabled": @YES, @"customIconPath": @"icon.png" } mutableCopy];
        NSMutableDictionary *initial = [@{ @"id": [@"plugin_" stringByAppendingString:Hello(i)],
                                           @"enabled": @YES, @"customIconPath": @"icon.png" } mutableCopy];
        if (i < 4) {
            action[@"customName"] = [NSString stringWithFormat:@"动作别名%lu", (unsigned long)i];
            initial[@"customName"] = [NSString stringWithFormat:@"初始别名%lu", (unsigned long)i];
        }
        [actionRows addObject:[action copy]];
        [initialRows insertObject:[initial copy] atIndex:0];
    }
    PreferencesDomain[@"AreaActionMenuConfig"] = [actionRows copy];
    PreferencesDomain[@"AreaInitialMenuConfig"] = [initialRows copy];
    NSDictionary *prefs = @{
        @"AreaActionMenuConfig": PreferencesDomain[@"AreaActionMenuConfig"],
        @"AreaInitialMenuConfig": PreferencesDomain[@"AreaInitialMenuConfig"]
    };
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:prefs
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    Check([data writeToFile:AliasPath atomically:YES], "write native SHELLX alias plist");
}
static void PersistAliases(void) {
    NSDictionary *prefs = @{
        @"AreaActionMenuConfig": PreferencesDomain[@"AreaActionMenuConfig"] ?: @[],
        @"AreaInitialMenuConfig": PreferencesDomain[@"AreaInitialMenuConfig"] ?: @[]
    };
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:prefs
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    Check([data writeToFile:AliasPath atomically:YES], "persist changed native SHELLX aliases");
}
static void SetAlias(NSString *menuKey, NSUInteger action, NSString *name) {
    NSMutableArray *rows = [PreferencesDomain[menuKey] mutableCopy];
    NSString *identifier = [@"plugin_" stringByAppendingString:Hello(action)];
    for (NSUInteger i = 0; i < rows.count; i++) {
        if (![rows[i][@"id"] isEqual:identifier]) continue;
        NSMutableDictionary *row = [rows[i] mutableCopy];
        if (name.length) row[@"customName"] = name;
        else [row removeObjectForKey:@"customName"];
        rows[i] = [row copy];
        break;
    }
    PreferencesDomain[menuKey] = [rows copy];
    PersistAliases();
}
static void CheckPair(FixtureWindow *area, NSUInteger action, NSString *expected, const char *label) {
    NSUInteger index = action - 1;
    Check([area.actionStack.arrangedSubviews[index].titleLabel.text isEqual:expected] &&
          [area.initialBottomBar.arrangedSubviews[3 - index].titleLabel.text isEqual:expected], label);
}
static void CheckSpringBoardTitles(FixtureWindow *area) {
    NSArray *actionExpected = @[@"动作别名1", @"动作别名2", @"动作别名3", @"四"];
    NSArray *initialExpected = @[@"动作别名1", @"动作别名2", @"动作别名3", @"四"];
    for (NSUInteger i = 0; i < actionExpected.count; i++) {
        Check([area.actionStack.arrangedSubviews[i].titleLabel.text isEqual:actionExpected[i]],
              "action bar uses shared SHELLX alias and Hello fallback");
        Check([area.initialBottomBar.arrangedSubviews[3 - i].titleLabel.text isEqual:initialExpected[i]],
              "initial bar uses same shared alias and Hello fallback");
    }
    NSDictionary *entry = PreferencesDomain[@"AreaActionMenuConfig"][2];
    Check([entry[@"enabled"] isEqual:@YES] && [entry[@"customIconPath"] isEqual:@"icon.png"] &&
          [entry[@"customName"] isEqual:@"动作别名3"], "menu refresh does not rewrite alias, icon or enabled state");
}
static void CheckLabels(FixturePage *page) {
    Check([page.tableView.visibleCells[0].textLabel.text isEqual:@"旧一"], "action1 preserves SHELLX alias");
    Check([page.tableView.visibleCells[1].textLabel.text isEqual:@"旧二"], "action2 preserves SHELLX alias");
    Check([page.tableView.visibleCells[2].textLabel.text isEqual:@"旧三"], "action3 preserves SHELLX alias");
    Check([page.tableView.visibleCells[3].textLabel.text isEqual:@"旧四"], "action4 preserves SHELLX alias");
    Check([page.tableView.visibleCells[4].textLabel.text isEqual:@"用户自定义"], "unrelated customName is untouched");
    Check([page.tableView.visibleCells[5].textLabel.text isEqual:@"取字"], "literal 取字 alias and order remain unchanged");
}
static void InstallNames(void) {
    RegisterPage("SSPluginsListController", NO);
    RegisterPage("SSMenuOrderController", NO);
    wuqin_shellxhellobridge_installSettingsNames();
    Check(HookCalls == 3, "list, menu cell and menu appear hooks install");
    Check(EventCount([@"register:" stringByAppendingString:@WUQIN_SHELLX_METADATA_COMPLETED]) == 1,
          "Preferences registers completion before any request");
}
static void TestSnapshotRows(void) {
    Host = @"com.apple.Preferences"; ConfigureSnapshotValid(); InstallNames();
    FixturePage *menu = [NSClassFromString(@"SSMenuOrderController") new]; ConfigureItems(menu);
    NSUInteger openedBefore = Opens;
    Appear(menu);
    Check([Events indexOfObject:@"original-menu"] < [Events indexOfObject:@"post:" WUQIN_SHELLX_METADATA_REQUEST],
          "menu original viewDidAppear runs before request");
    CheckLabels(menu);
    NSUInteger openedAfterAppear = Opens;
    [menu tableView:menu.tableView cellForRowAtIndexPath:[NSIndexPath indexPathWithIndex:5]];
    Check(Opens == openedAfterAppear, "cell factory performs no snapshot IO");
    Check(openedAfterAppear > openedBefore, "menu visit reads bounded snapshot");
    Check(menu.selection.firstIndex == 2, "menu selection is preserved");
    Check(EventCount(@"post:" WUQIN_SHELLX_METADATA_REQUEST) <= 2, "delayed reads are finite");
    // Unchanged completion does not cancel bounded retries.
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    NSUInteger requestsAfterUnchanged = EventCount([@"post:" stringByAppendingString:@WUQIN_SHELLX_METADATA_REQUEST]);
    Advance(3.0);
    Check(EventCount([@"post:" stringByAppendingString:@WUQIN_SHELLX_METADATA_REQUEST]) == requestsAfterUnchanged + 2,
          "unchanged completion keeps bounded retries");
    // Keep two visible menu controllers in the weak page set. Completion must refresh
    // both, while a presented controller is excluded by the visibility guard.
    FixturePage *secondMenu = [NSClassFromString(@"SSMenuOrderController") new]; ConfigureItems(secondMenu);
    Appear(secondMenu);
    Write(@[Row(1, @"更新一"), Row(2, @"更新二"), Row(3, @"更新三"), Row(4, @"更新四")]);
    NSUInteger requestsBeforeChangedCompletion = EventCount([@"post:" stringByAppendingString:@WUQIN_SHELLX_METADATA_REQUEST]);
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    NSArray *aliases = @[@"旧一", @"旧二", @"旧三", @"旧四"];
    for (NSUInteger i = 0; i < 4; i++) {
        Check([menu.tableView.visibleCells[i].textLabel.text isEqual:aliases[i]],
              "completion keeps SHELLX aliases on first visible menu");
        Check([secondMenu.tableView.visibleCells[i].textLabel.text isEqual:aliases[i]],
              "completion keeps SHELLX aliases on second visible menu");
    }
    Advance(3.0);
    Check(EventCount([@"post:" stringByAppendingString:@WUQIN_SHELLX_METADATA_REQUEST]) == requestsBeforeChangedCompletion,
          "changed completion cancels stale retries");
    secondMenu.presentedViewController = [UIViewController new];
    Write(@[Row(2, @"被遮挡")]); notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check([secondMenu.tableView.visibleCells[1].textLabel.text isEqual:@"旧二"], "presented menu rejects completion update");

}
static void TestListOrderingAndNil(void) {
    Host = @"com.apple.Preferences"; ConfigureSnapshotValid(); InstallNames();
    FixturePage *list = [NSClassFromString(@"SSPluginsListController") new];
    NSUInteger before = Opens; Appear(list);
    Check(ListAppears == 1 && Reloads == 1, "list original appear then one native reload");
    Check([Events indexOfObject:@"original-list"] < [Events indexOfObject:@"reload-list"],
          "list original viewDidAppear is called first");
    Check(Opens > before, "list visit reads baseline snapshot");
    Write(@[Row(1, @"列表一"), Row(2, @"列表二"), Row(3, @"列表三"), Row(4, @"列表四")]);
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check(Reloads >= 2, "changed Hello action names reload the visible list immediately");
    [list viewDidDisappear:YES];
    unsigned oldOpens = Opens; Advance(3.0);
    Check(Opens == oldOpens, "hidden list rejects all delayed stale updates");
    NilPath = YES; FixturePage *menu = [NSClassFromString(@"SSMenuOrderController") new];
    ConfigureItems(menu); Appear(menu); Check(menu != nil, "nil rooted path is harmless");
}
static void TestMalformedAndOversized(void) {
    Host = @"com.apple.Preferences"; ConfigureSnapshotValid(); InstallNames();
    FixturePage *menu = [NSClassFromString(@"SSMenuOrderController") new]; ConfigureItems(menu);
    // Establish a good presentation, then prove invalid reads preserve it.
    Write(@[Row(1, @"保留"), Row(2, @"二"), Row(4, @"四")]); Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"旧二"], "SHELLX alias remains over a good Hello snapshot");
    Write(@{ @"not": @"an array" }); Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"旧二"], "invalid plist preserves last SHELLX alias");
    Unlink(); Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"旧二"], "missing snapshot preserves last SHELLX alias");
    NSMutableData *big = [NSMutableData dataWithLength:(512 * 1024) + 1];
    Check([big writeToFile:Snapshot atomically:YES], "write oversized temporary snapshot");
    Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"旧二"], "oversized snapshot preserves last SHELLX alias");
}
static void TestPreferencesHostGuard(void) {
    Host = @"com.apple.springboard"; ConfigureSnapshotValid();
    RegisterPage("SSPluginsListController", NO); RegisterPage("SSMenuOrderController", NO);
    wuqin_shellxhellobridge_installSettingsNames();
    Check(HookCalls == 0 && Observers.count == 0, "names adapter rejects SpringBoard host");
}
static void TestNamesABIGuards(BOOL badList, BOOL badMenu) {
    Host = @"com.apple.Preferences"; ConfigureSnapshotValid();
    RegisterPage("SSPluginsListController", badList);
    Class menu = RegisterPage("SSMenuOrderController", badMenu);
    if (badMenu) {
        class_addMethod(menu, @selector(tableView:cellForRowAtIndexPath:), (IMP)Sync, "v@:");
    }
    wuqin_shellxhellobridge_installSettingsNames();
    unsigned expected = badList ? 2 : (badMenu ? 1 : 3);
    Check(HookCalls == expected, "incompatible names ABI is rejected without unsafe call");
}
static void TestSpringBoard(void) {
    Host = @"com.apple.springboard"; ConfigureSnapshotValid(); ConfigureOldAliases(); RegisterManager();
    wuqin_shellxhellobridge_installPluginNameRefresh();
    [[NSNotificationCenter defaultCenter] postNotificationName:NSBundleDidLoadNotification object:nil];
    Check(HookCalls == 2, "SpringBoard reload and plugin lookup hooks install with valid ABI");
    FixtureWindow *area = (FixtureWindow *)[NSClassFromString(@"SSAreaCaptureWindow") new];
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    Check(SyncCalls == 1 && OriginalReloads == 1, "native sync precedes original area reload");
    Check([Events indexOfObject:@"native-sync"] < [Events indexOfObject:@"native-area-reload"],
          "sync happens before UI rebuild");
    CheckSpringBoardTitles(area);
    // Editing one native menu changes only that plist. The next SpringBoard
    // rebuild shows that action's latest alias in both menu bars.
    SetAlias(@"AreaInitialMenuConfig", 1, @"初始改名一");
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckPair(area, 1, @"初始改名一", "initial-menu alias edit is mirrored into both displayed bars");
    SetAlias(@"AreaActionMenuConfig", 1, @"控制改名一");
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckPair(area, 1, @"控制改名一", "action-menu alias edit is mirrored into both displayed bars");
    SetAlias(@"AreaInitialMenuConfig", 2, @"初始改名二");
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckPair(area, 2, @"初始改名二", "action 2 initial edit is synchronized independently");
    SetAlias(@"AreaActionMenuConfig", 2, @"控制改名二");
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckPair(area, 2, @"控制改名二", "action 2 control edit is synchronized independently");
    SetAlias(@"AreaInitialMenuConfig", 3, @"初始改名三");
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckPair(area, 3, @"初始改名三", "action 3 initial edit is synchronized independently");
    SetAlias(@"AreaActionMenuConfig", 3, @"控制改名三");
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckPair(area, 3, @"控制改名三", "action 3 control edit is synchronized independently");
    SetAlias(@"AreaInitialMenuConfig", 4, @"初始改名四");
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckPair(area, 4, @"初始改名四", "action 4 initial edit is synchronized independently");
    SetAlias(@"AreaActionMenuConfig", 4, @"控制改名四");
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckPair(area, 4, @"控制改名四", "action 4 control edit is synchronized independently");
    SetAlias(@"AreaInitialMenuConfig", 4, @"同时初始四");
    SetAlias(@"AreaActionMenuConfig", 4, @"同时控制四");
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckPair(area, 4, @"同时控制四", "simultaneous changes prefer action menu");
    Check([@"invalid plist" writeToFile:AliasPath atomically:YES encoding:NSUTF8StringEncoding error:NULL],
          "write temporarily invalid alias plist");
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckPair(area, 4, @"同时控制四", "unreadable alias config preserves last shared display value");
    PersistAliases();
    SetAlias(@"AreaActionMenuConfig", 1, nil);
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    Check([area.actionStack.arrangedSubviews[0].titleLabel.text isEqual:@"一"] &&
          [area.initialBottomBar.arrangedSubviews[3].titleLabel.text isEqual:@"一"],
          "cleared winning alias falls back on both bars without stale name");
    Check([PreferencesDomain[@"AreaInitialMenuConfig"][3][@"customName"] isEqual:@"初始改名一"] &&
          PreferencesDomain[@"AreaActionMenuConfig"][0][@"customName"] == nil,
          "display sync never rewrites either SHELLX menu configuration");
    SyncCalls = 0; notify_post(WUQIN_SHELLX_METADATA_REQUEST);
    notify_post(WUQIN_SHELLX_METADATA_REQUEST); notify_post(WUQIN_SHELLX_METADATA_REQUEST);
    Advance(0.01);
    Check(SyncCalls == 1, "three same-turn requests coalesce to one sync");
    Check(EventCount([@"post:" stringByAppendingString:@WUQIN_SHELLX_METADATA_COMPLETED]) == 1,
          "one sync posts one completion wakeup");
    notify_post(WUQIN_SHELLX_METADATA_REQUEST); Advance(0);
    Advance(.5); Check(SyncCalls == 1, "SpringBoard throttle holds the next sync");
    Advance(.6); Check(SyncCalls == 2, "throttle releases after one second");
}
static void TestManagerGuards(void) {
    Host = @"com.apple.springboard"; RegisterManager();
    wuqin_shellxhellobridge_installPluginNameRefresh();
    [[NSNotificationCenter defaultCenter] postNotificationName:NSBundleDidLoadNotification object:nil];
    id area = [NSClassFromString(@"SSAreaCaptureWindow") new];
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    Check(SyncCalls == 0, "manager ABI or nil/exception guard skips native call");
    Check(OriginalReloads == 1, "manager guard still preserves original UI reload");
}
static void TestOffMain(void) {
    Host = @"com.apple.Preferences"; ConfigureSnapshotValid();
    RegisterPage("SSPluginsListController", NO); RegisterPage("SSMenuOrderController", NO);
    // The fixture is deliberately main-thread deterministic; this mode checks
    // the public entry's main-thread guard by invoking it from a pthread.
    OffMainReturned = NO;
    pthread_t thread; pthread_create(&thread, NULL, OffMainEntry, NULL);
    pthread_join(thread, NULL);
    Check(OffMainReturned && HookCalls == 0 && Observers.count == 0, "off-main install is ignored");
}
int main(int argc, char **argv) {
    @autoreleasepool {
        Mode = argc > 1 ? [NSString stringWithUTF8String:argv[1]] : @"snapshot";
        Events = [NSMutableArray array]; Jobs = [NSMutableArray array];
        Observers = [NSMutableDictionary dictionary]; PreferencesDomain = [NSMutableDictionary dictionary];
        StateDomain = [NSMutableDictionary dictionary];
        Directory = NSTemporaryDirectory();
        Snapshot = [Directory stringByAppendingPathComponent:
                    [NSString stringWithFormat:@"wuqin-names-%d.plist", getpid()]];
        AliasPath = [Directory stringByAppendingPathComponent:
                     [NSString stringWithFormat:@"wuqin-shellx-aliases-%d.plist", getpid()]];
        Host = @"com.apple.Preferences";
        Method bundle = class_getInstanceMethod(NSBundle.class, @selector(bundleIdentifier));
        IMP original = method_setImplementation(bundle, (IMP)FakeBundle);
        Method uptime = class_getInstanceMethod(NSProcessInfo.class, @selector(systemUptime));
        IMP originalUptime = method_setImplementation(uptime, (IMP)FixtureUptime);
        if ([Mode isEqual:@"snapshot"]) TestSnapshotRows();
        else if ([Mode isEqual:@"preferences"]) TestListOrderingAndNil();
        else if ([Mode isEqual:@"springboard"]) TestSpringBoard();
        else if ([Mode isEqual:@"other"]) TestPreferencesHostGuard();
        else if ([Mode isEqual:@"off-main"]) TestOffMain();
        else if ([Mode isEqual:@"bad-list-abi"]) TestNamesABIGuards(YES, NO);
        else if ([Mode isEqual:@"bad-menu-abi"]) TestNamesABIGuards(NO, YES);
        else if ([Mode isEqual:@"bad-manager-shared-abi"] || [Mode isEqual:@"bad-manager-sync-abi"] ||
                 [Mode isEqual:@"nil-manager"] || [Mode isEqual:@"throw-manager"]) {
            NilManager = [Mode isEqual:@"nil-manager"]; ThrowManager = [Mode isEqual:@"throw-manager"]; TestManagerGuards();
        } else if ([Mode isEqual:@"late-class"]) TestMalformedAndOversized();
        else { fprintf(stderr, "unknown test mode: %s\n", Mode.UTF8String); return 2; }
        method_setImplementation(uptime, originalUptime);
        method_setImplementation(bundle, original); Unlink();
        if (Failures) { fprintf(stderr, "FAIL names host runtime %s: %u/%u assertions failed\n", Mode.UTF8String, Failures, Checks); return 1; }
        printf("PASS names host runtime %s: %u assertions (mock Foundation/UIKit/Substrate/notify; not iOS)\n", Mode.UTF8String, Checks);
    }
    return 0;
}
