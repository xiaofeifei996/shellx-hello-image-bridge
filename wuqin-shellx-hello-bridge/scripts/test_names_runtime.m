// Host-only fixture: compile this translation unit, not separate adapter copies.
// Production .m files are included below without rewriting their implementation.
#import <Foundation/Foundation.h>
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
#include <sys/time.h>
#include <pthread.h>

static unsigned Checks, Failures, HookCalls, Opens, SyncCalls, SharedCalls;
static unsigned ListAppears, MenuAppears, Reloads, CellCalls, OriginalReloads;
static NSString *Host, *Mode, *Snapshot, *Directory, *AliasPath, *HelloPath;
static NSMutableArray<NSString *> *Events;
static NSMutableArray<NSDictionary *> *Jobs;
static NSMutableDictionary<NSNumber *, NSDictionary *> *Observers;
static NSMutableDictionary<NSString *, id> *PreferencesDomain;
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
        Check(NilPath || [path hasSuffix:@".media/shellx_plugins.plist"], "snapshot path is native metadata only");
        return NilPath ? nil : Snapshot;
    }
    if ([path hasSuffix:@"com.iosdump.screenshotshell.plist"]) return AliasPath;
    if ([path hasSuffix:@"cn.zqbb.HelloKbAI.plist"]) return HelloPath;
    Check(NO, "only native metadata paths are touched");
    return nil;
}
static int FixtureOpen(const char *path, int flags, ...) {
    Opens++;
    Check((flags & O_ACCMODE) == O_RDONLY, "snapshot opened read-only");
    Check((flags & O_NOFOLLOW) != 0, "snapshot does not follow symlinks");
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

// Import system headers before these substitutions so only adapter calls are
// intercepted. In particular no real Darwin notification is ever emitted.
static NSMutableDictionary<NSString *, NSMutableDictionary *> *StateDomain;
static Boolean FixtureStateSync(CFStringRef domain) {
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
#define CFPreferencesAppSynchronize FixtureStateSync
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
    return target && event == UIControlEventTouchUpInside ? @[self.fixtureAction] : @[];
}
@end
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
@property(nonatomic) BOOL initialMenuPage;
- (BOOL)isActionMenu;
- (BOOL)isFloatMenu;
- (BOOL)isEditorMenu;
- (BOOL)isMarkMenu;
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
- (BOOL)isActionMenu { return !self.initialMenuPage; }
- (BOOL)isFloatMenu { return NO; }
- (BOOL)isEditorMenu { return NO; }
- (BOOL)isMarkMenu { return NO; }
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
static NSString *Hello(NSUInteger number);
static NSDictionary *Row(NSUInteger number, id name);
static NSArray *DefaultMenuRows(NSString *key) {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSUInteger i = 1; i <= 4; i++) {
        [rows addObject:@{ @"id": [@"plugin_" stringByAppendingString:Hello(i)],
                           @"enabled": @YES,
                           @"name": [NSString stringWithFormat:@"默认%lu", (unsigned long)i] }];
    }
    return [key isEqualToString:@"AreaInitialMenuConfig"] ? [[rows reverseObjectEnumerator] allObjects] : [rows copy];
}
static FixtureStack *BuildButtons(FixtureWindow *window, NSString *key, NSString *action) {
    NSMutableArray *buttons = [NSMutableArray array];
    NSArray *rows = PreferencesDomain[key] ?: DefaultMenuRows(key);
    for (NSDictionary *entry in rows) {
        if (![entry[@"enabled"] boolValue]) continue;
        UIControl *button = [UIControl new];
        id plugin = [window pluginForId:entry[@"id"]];
        button.fixtureAction = plugin ? action : @"other:";
        button.fixtureIdentifier = WuqinHelloRowIdentifier(entry[@"id"]);
        button.titleLabel = [UILabel new];
        button.titleLabel.text = entry[@"customName"];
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

static void InstallItems(FixturePage *page, NSArray *items) {
    page.items = items;
    NSMutableArray *cells = [NSMutableArray array];
    for (NSUInteger i = 0; i < page.items.count; i++)
        [cells addObject:[page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathWithIndex:i]]];
    page.tableView.visibleCells = cells;
}
static void ConfigureItems(FixturePage *page) {
    InstallItems(page, @[
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(1)], @"name": @"默认1", @"customName": @"旧一" },
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(2)], @"name": @"默认2", @"customName": @"旧二" },
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(3)], @"name": @"默认3", @"customName": @"取字" },
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(4)], @"name": @"默认4", @"customName": @"翻译" },
        @{ @"id": @"unrelated", @"name": @"其他", @"customName": @"用户自定义" },
        @{ @"id": @"取字", @"name": @"取字" },
    ]);
}
static NSArray *MenuRows(NSString *prefix) {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSUInteger i = 1; i <= 4; i++)
        [rows addObject:@{ @"id": [@"plugin_" stringByAppendingString:Hello(i)],
                           @"name": [NSString stringWithFormat:@"默认%lu", (unsigned long)i],
                           @"customName": [NSString stringWithFormat:@"%@%lu", prefix, (unsigned long)i] }];
    return [rows copy];
}
static void WriteAliasFile(void);
static void SetItemAlias(FixturePage *page, NSString *key, NSUInteger index, NSString *value) {
    NSMutableArray *rows = [NSMutableArray arrayWithArray:page.items];
    NSMutableDictionary *row = [NSMutableDictionary dictionaryWithDictionary:rows[index]];
    row[@"customName"] = value;
    rows[index] = row;
    InstallItems(page, [rows copy]);
    PreferencesDomain[key] = [rows copy];
    WriteAliasFile();
}
static void ConfigureSnapshotValid(void) {
    Write(@[
        Row(1, @"一"), Row(2, @"二"), Row(3, @"三"),
        Row(4, @"四"),
        @{ @"identifier": Hello(5), @"name": @"越界" },
        @{ @"identifier": @"not-hello", @"name": @"外部" },
    ]);
}
static void ConfigureOldAliases(void) {
    // Only Hello actions 3 and 4 are enabled, matching the real menu layout:
    // the action bar keeps enabled rows in order; the initial bar is reversed.
    NSMutableArray *rows = [NSMutableArray array];
    for (NSUInteger i = 5; i >= 1; i--) {
        BOOL enabled = (i == 3 || i == 4);
        [rows addObject:@{ @"id": [@"plugin_" stringByAppendingString:Hello(i)],
                           @"enabled": @(enabled), @"customIconPath": @"icon.png",
                           @"customName": [NSString stringWithFormat:@"别名%lu", (unsigned long)i] }];
    }
    PreferencesDomain[@"AreaActionMenuConfig"] = [[rows reverseObjectEnumerator] allObjects];
    NSMutableArray *initialRows = [NSMutableArray array];
    for (NSUInteger i = 5; i >= 1; i--) {
        BOOL enabled = (i == 3 || i == 4);
        [initialRows addObject:@{ @"id": [@"plugin_" stringByAppendingString:Hello(i)],
                                  @"enabled": @(enabled), @"customIconPath": @"icon.png",
                                  @"customName": [NSString stringWithFormat:@"初始%lu", (unsigned long)i] }];
    }
    [initialRows addObject:@{ @"id": @"plugin_other.native", @"enabled": @YES, @"customName": @"其他" }];
    PreferencesDomain[@"AreaInitialMenuConfig"] = [initialRows copy];
}
static void WriteAliasFile(void) {
    // SHELLX's restore-defaults removes the whole menu key; reproduce that
    // instead of writing an empty array so missing-key semantics are tested.
    NSMutableDictionary *domain = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"AreaActionMenuConfig", @"AreaInitialMenuConfig"])
        if (PreferencesDomain[key]) domain[key] = PreferencesDomain[key];
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:domain
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    Check(data != nil && [data writeToFile:AliasPath atomically:YES], "write temporary alias plist");
}
static void SetAlias(NSString *key, NSUInteger index, NSString *value) {
    NSMutableArray *rows = [NSMutableArray arrayWithArray:PreferencesDomain[key]];
    NSMutableDictionary *row = [NSMutableDictionary dictionaryWithDictionary:rows[index]];
    row[@"customName"] = value;
    rows[index] = row;
    PreferencesDomain[key] = [rows copy];
}
static void CheckActionBar(FixtureWindow *area, NSArray *expected) {
    Check(area.actionStack.arrangedSubviews.count == expected.count, "action bar has the enabled rows");
    for (NSUInteger i = 0; i < expected.count && i < area.actionStack.arrangedSubviews.count; i++)
        Check([area.actionStack.arrangedSubviews[i].titleLabel.text isEqual:expected[i]],
              "action bar follows the per-action rule");
}
static void CheckInitialBar(FixtureWindow *area, NSDictionary<NSString *, NSString *> *expected) {
    Check(area.initialBottomBar.arrangedSubviews.count > 0, "initial bar retains native controls");
    NSUInteger helloCount = 0;
    NSUInteger enabledActionCount = 0;
    for (UIControl *control in area.actionStack.arrangedSubviews)
        if (WuqinHelloActionIdentifier(control.fixtureIdentifier)) enabledActionCount++;
    for (UIControl *control in area.initialBottomBar.arrangedSubviews) {
        if (WuqinHelloActionIdentifier(control.fixtureIdentifier)) {
            helloCount++;
            Check(!control.hidden, "Hello action is restored and visible in the initial bar");
            NSString *title = expected[control.fixtureIdentifier];
            Check(title != nil && [control.titleLabel.text isEqual:title],
                  "initial bar shows the same name as the action menu");
        } else {
            Check(!control.hidden, "unrelated initial control remains visible");
        }
    }
    Check(helloCount > 0 && helloCount == enabledActionCount,
          "both bars keep all enabled Hello actions visible");
}
static void CheckLabels(FixturePage *page) {
    Check([page.tableView.visibleCells[0].textLabel.text isEqual:@"旧一"], "action1 shows its SHELLX alias by default");
    Check([page.tableView.visibleCells[1].textLabel.text isEqual:@"旧二"], "action2 shows its SHELLX alias by default");
    Check([page.tableView.visibleCells[2].textLabel.text isEqual:@"取字"], "action3 shows its SHELLX alias by default");
    Check([page.tableView.visibleCells[3].textLabel.text isEqual:@"翻译"], "action4 shows its SHELLX alias by default");
    Check([page.tableView.visibleCells[4].textLabel.text isEqual:@"用户自定义"], "unrelated customName is untouched");
    Check([page.tableView.visibleCells[5].textLabel.text isEqual:@"取字"], "literal 取字 alias and order remain unchanged");
}
static void InstallNames(void) {
    RegisterPage("SSPluginsListController", NO);
    RegisterPage("SSMenuOrderController", NO);
    wuqin_shellxhellobridge_installSettingsNames();
    Check(HookCalls == 4, "list, menu cell, menu reload and menu appear hooks install");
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
    Check([StateDomain[@"com.wuqin.shellxhellobridge.namestate"][@"action-menu"] isKindOfClass:[NSDictionary class]],
          "Preferences menu page stores state in the shared action-menu scope");
    // Editing a Hello alias on this page must update the visible row at once.
    NSMutableArray *editOne = [NSMutableArray array];
    for (NSUInteger i = 0; i < menu.items.count; i++) {
        NSMutableDictionary *item = [NSMutableDictionary dictionaryWithDictionary:menu.items[i]];
        if (i == 0) item[@"customName"] = @"实时一";
        [editOne addObject:item];
    }
    menu.items = [editOne copy];
    [menu reloadSpecifiers];
    Check([menu.tableView.visibleCells[0].textLabel.text isEqual:@"实时一"],
          "SHELLX alias edit refreshes the current menu row without re-entering");
    UITableViewCell *editedCell = [menu tableView:menu.tableView cellForRowAtIndexPath:[NSIndexPath indexPathWithIndex:0]];
    Check([editedCell.textLabel.text isEqual:@"实时一"], "rebuilt cell shows the edited alias");
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"旧二"], "other rows keep their aliases");
    NSMutableArray *restoreOne = [NSMutableArray array];
    for (NSUInteger i = 0; i < menu.items.count; i++) {
        NSMutableDictionary *item = [NSMutableDictionary dictionaryWithDictionary:menu.items[i]];
        if (i == 0) item[@"customName"] = @"旧一";
        [restoreOne addObject:item];
    }
    menu.items = [restoreOne copy];
    [menu reloadSpecifiers];
    Check([menu.tableView.visibleCells[0].textLabel.text isEqual:@"旧一"], "restoring the alias updates in place too");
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
    // A Hello change on action 2 alone: only action 2 leaves its SHELLX alias.
    Write(@[Row(1, @"一"), Row(2, @"看图识字"), Row(3, @"三"), Row(4, @"四")]);
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check([menu.tableView.visibleCells[0].textLabel.text isEqual:@"旧一"] &&
          [menu.tableView.visibleCells[1].textLabel.text isEqual:@"看图识字"] &&
          [menu.tableView.visibleCells[2].textLabel.text isEqual:@"取字"] &&
          [menu.tableView.visibleCells[3].textLabel.text isEqual:@"翻译"],
          "only the action Hello renamed switches to the Hello name");
    // Keep two visible menu controllers in the weak page set. Completion must refresh
    // both, while a presented controller is excluded by the visibility guard.
    FixturePage *secondMenu = [NSClassFromString(@"SSMenuOrderController") new]; ConfigureItems(secondMenu);
    Appear(secondMenu);
    Check([secondMenu.tableView.visibleCells[0].textLabel.text isEqual:@"旧一"] &&
          [secondMenu.tableView.visibleCells[1].textLabel.text isEqual:@"看图识字"] &&
          [secondMenu.tableView.visibleCells[2].textLabel.text isEqual:@"取字"] &&
          [secondMenu.tableView.visibleCells[3].textLabel.text isEqual:@"翻译"],
          "a second menu resolves the same per-action state");
    // Hello renames action 3 too; action 2 and action 3 show Hello, 1 and 4 keep aliases.
    Write(@[Row(1, @"一"), Row(2, @"看图识字"), Row(3, @"取字助手"), Row(4, @"四")]);
    NSUInteger requestsBeforeChangedCompletion = EventCount([@"post:" stringByAppendingString:@WUQIN_SHELLX_METADATA_REQUEST]);
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check([menu.tableView.visibleCells[0].textLabel.text isEqual:@"旧一"] &&
          [menu.tableView.visibleCells[1].textLabel.text isEqual:@"看图识字"] &&
          [menu.tableView.visibleCells[2].textLabel.text isEqual:@"取字助手"] &&
          [menu.tableView.visibleCells[3].textLabel.text isEqual:@"翻译"],
          "completion refreshes each renamed action on the first visible menu");
    Check([secondMenu.tableView.visibleCells[0].textLabel.text isEqual:@"旧一"] &&
          [secondMenu.tableView.visibleCells[1].textLabel.text isEqual:@"看图识字"] &&
          [secondMenu.tableView.visibleCells[2].textLabel.text isEqual:@"取字助手"] &&
          [secondMenu.tableView.visibleCells[3].textLabel.text isEqual:@"翻译"],
          "completion refreshes each renamed action on the second visible menu");
    Advance(3.0);
    Check(EventCount([@"post:" stringByAppendingString:@WUQIN_SHELLX_METADATA_REQUEST]) == requestsBeforeChangedCompletion,
          "changed completion cancels stale retries");
    secondMenu.presentedViewController = [UIViewController new];
    Write(@[Row(2, @"被遮挡")]); notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check([secondMenu.tableView.visibleCells[1].textLabel.text isEqual:@"看图识字"], "presented menu rejects completion update");

}
static void TestListOrderingAndNil(void) {
    Host = @"com.apple.Preferences"; ConfigureSnapshotValid(); InstallNames();
    FixturePage *list = [NSClassFromString(@"SSPluginsListController") new];
    NSUInteger before = Opens; Appear(list);
    Check(ListAppears == 1 && Reloads == 1, "list original appear then one native reload");
    Check([Events indexOfObject:@"original-list"] < [Events indexOfObject:@"reload-list"],
          "list original viewDidAppear is called first");
    Check(Opens > before, "list visit reads baseline snapshot");
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check(Reloads == 1, "unchanged snapshot does not reload visible list again");
    Write(@[Row(2, @"列表已更新")]);
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check(Reloads == 2, "changed action2 name reloads visible list once");
    Write(@[Row(2, @"列表已更新"), Row(3, @"action3已更新")]);
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check(Reloads == 3, "action3-only change reloads visible list");
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check(Reloads == 3, "same updated action3 snapshot is not redundantly reloaded");
    Write(@[Row(2, @"列表已更新"), Row(3, @"action3已更新"), Row(4, @"action4已更新")]);
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check(Reloads == 4, "action4-only change reloads visible list");
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check(Reloads == 4, "same updated action4 snapshot is not redundantly reloaded");
    Write(@[Row(1, @"一"), Row(2, @"列表已更新"), Row(3, @"action3已更新"), Row(4, @"action4已更新")]);
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check(Reloads == 5, "action1-only change reloads visible list");
    [list viewDidDisappear:YES];
    unsigned oldOpens = Opens; Advance(3.0);
    Check(Opens == oldOpens, "hidden list rejects all delayed stale updates");
    NilPath = YES; FixturePage *menu = [NSClassFromString(@"SSMenuOrderController") new];
    ConfigureItems(menu); Appear(menu); Check(menu != nil, "nil rooted path is harmless");
}
static void TestMalformedAndOversized(void) {
    Host = @"com.apple.Preferences"; ConfigureSnapshotValid(); InstallNames();
    FixturePage *menu = [NSClassFromString(@"SSMenuOrderController") new]; ConfigureItems(menu);
    // Aliases win by default, then a Hello rename of action 2 alone becomes visible.
    Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"旧二"], "aliases win before any Hello edit");
    Write(@[Row(1, @"一"), Row(2, @"新二"), Row(4, @"四")]);
    Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"新二"], "good snapshot is applied before failure");
    Write(@[Row(1, @"一"), Row(1, @"重复一"), Row(2, @"新二"), Row(3, @" "), Row(4, @"")]);
    Appear(menu);
    Check([menu.tableView.visibleCells[0].textLabel.text isEqual:@"旧一"], "ambiguous name restores alias");
    Check([menu.tableView.visibleCells[3].textLabel.text isEqual:@"翻译"], "blank name restores alias");
    Write(@{ @"not": @"an array" }); Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"新二"], "invalid plist preserves last good visible name");
    Unlink(); Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"新二"], "missing snapshot preserves last good visible name");
    NSMutableData *big = [NSMutableData dataWithLength:(512 * 1024) + 1];
    Check([big writeToFile:Snapshot atomically:YES], "write oversized temporary snapshot");
    Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"新二"], "oversized snapshot preserves last good visible name");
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
    unsigned expected = badList ? 3 : (badMenu ? 1 : 4);
    Check(HookCalls == expected, "incompatible names ABI is rejected without unsafe call");
}
static void TestSpringBoard(void) {
    ConfigureSnapshotValid();
    Host = @"com.apple.springboard"; ConfigureOldAliases(); WriteAliasFile(); RegisterManager();
    wuqin_shellxhellobridge_installPluginNameRefresh();
    [[NSNotificationCenter defaultCenter] postNotificationName:NSBundleDidLoadNotification object:nil];
    Check(HookCalls == 2, "SpringBoard reload and lookup hooks installs with valid ABI");
    FixtureWindow *area = (FixtureWindow *)[NSClassFromString(@"SSAreaCaptureWindow") new];
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    Check(SyncCalls == 1 && OriginalReloads == 1, "native sync precedes original area reload");
    // Only action.3 and action.4 are enabled. AreaActionMenuConfig order is 1..5
    // (enabled 3 then 4); AreaInitialMenuConfig order is 5..1 (enabled 4 then 3).
    CheckActionBar(area, @[@"别名3", @"别名4"]);
    CheckInitialBar(area, @{ Hello(3): @"别名3", Hello(4): @"别名4" });
    // Hello renames only action 4. Only action 4 switches to the new Hello name.
    Write(@[Row(1, @"一"), Row(2, @"二"), Row(3, @"三"), Row(4, @"纠错润色")]);
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"别名3", @"纠错润色"]);
    CheckInitialBar(area, @{ Hello(3): @"别名3", Hello(4): @"纠错润色" });
    // SHELLX then edits action 3's alias; action 4 keeps Hello's newer name.
    SetAlias(@"AreaActionMenuConfig", 2, @"认字");
    SetAlias(@"AreaInitialMenuConfig", 2, @"认字");
    WriteAliasFile();
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"认字", @"纠错润色"]);
    CheckInitialBar(area, @{ Hello(3): @"认字", Hello(4): @"纠错润色" });
    // Hello renames action 3. Action 3 follows Hello again, action 4 stays as it was.
    Write(@[Row(1, @"一"), Row(2, @"二"), Row(3, @"看图识字"), Row(4, @"纠错润色")]);
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"看图识字", @"纠错润色"]);
    CheckInitialBar(area, @{ Hello(3): @"看图识字", Hello(4): @"纠错润色" });
    // A Hello change on an action that is not enabled in SHELLX does not disturb the others.
    Write(@[Row(1, @"你一"), Row(2, @"二"), Row(3, @"看图识字"), Row(4, @"纠错润色")]);
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"看图识字", @"纠错润色"]);
    CheckInitialBar(area, @{ Hello(3): @"看图识字", Hello(4): @"纠错润色" });
    Check(PreferencesDomain[@"AreaActionMenuConfig"][0][@"customName"] != nil &&
          PreferencesDomain[@"AreaActionMenuConfig"][1][@"customName"] != nil,
          "user aliases and enabled state are never rewritten");
    Check([Events indexOfObject:@"native-sync"] < [Events indexOfObject:@"native-area-reload"],
          "sync happens before UI rebuild");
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
static void ConfigureFourAliases(void) {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSUInteger i = 1; i <= 4; i++) {
        [rows addObject:@{ @"id": [@"plugin_" stringByAppendingString:Hello(i)],
                           @"enabled": @YES,
                           @"customName": [NSString stringWithFormat:@"别%lu", (unsigned long)i] }];
    }
    PreferencesDomain[@"AreaActionMenuConfig"] = [rows copy];
    PreferencesDomain[@"AreaInitialMenuConfig"] = [rows copy];
}
static void TestPerAction(void) {
    Host = @"com.apple.springboard"; ConfigureFourAliases(); WriteAliasFile(); RegisterManager();
    wuqin_shellxhellobridge_installPluginNameRefresh();
    [[NSNotificationCenter defaultCenter] postNotificationName:NSBundleDidLoadNotification object:nil];
    FixtureWindow *area = (FixtureWindow *)[NSClassFromString(@"SSAreaCaptureWindow") new];
    // Every action starts with its SHELLX alias.
    Write(@[Row(1, @"看一"), Row(2, @"看二"), Row(3, @"看三"), Row(4, @"看四")]);
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"别1", @"别2", @"别3", @"别4"]);
    CheckInitialBar(area, @{ Hello(1): @"别1", Hello(2): @"别2", Hello(3): @"别3", Hello(4): @"别4" });
    Check([StateDomain[@"com.wuqin.shellxhellobridge.namestate"][@"action-menu"] isKindOfClass:[NSDictionary class]],
          "SpringBoard action menu uses the shared action-menu state scope");
    // Hello changes action 2 only: only action 2 shows the new Hello name.
    Write(@[Row(1, @"看一"), Row(2, @"新二"), Row(3, @"看三"), Row(4, @"看四")]);
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"别1", @"新二", @"别3", @"别4"]);
    CheckInitialBar(area, @{ Hello(1): @"别1", Hello(2): @"新二", Hello(3): @"别3", Hello(4): @"别4" });
    // SHELLX edits action 1's alias: action 1 shows the new alias, action 2 stays Hello.
    SetAlias(@"AreaActionMenuConfig", 0, @"新别1");
    SetAlias(@"AreaInitialMenuConfig", 0, @"新别1");
    WriteAliasFile();
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"新别1", @"新二", @"别3", @"别4"]);
    CheckInitialBar(area, @{ Hello(1): @"新别1", Hello(2): @"新二", Hello(3): @"别3", Hello(4): @"别4" });
    // Hello changes action 4: action 4 follows Hello; everything else is untouched.
    Write(@[Row(1, @"看一"), Row(2, @"新二"), Row(3, @"看三"), Row(4, @"新四")]);
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"新别1", @"新二", @"别3", @"新四"]);
    CheckInitialBar(area, @{ Hello(1): @"新别1", Hello(2): @"新二", Hello(3): @"别3", Hello(4): @"新四" });
    // SHELLX edits action 2's alias to the same visible name as Hello: alias wins again.
    SetAlias(@"AreaActionMenuConfig", 1, @"新二");
    SetAlias(@"AreaInitialMenuConfig", 1, @"新二");
    WriteAliasFile();
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"新别1", @"新二", @"别3", @"新四"]);
    // SHELLX removes action 3's alias: it falls back to Hello's name.
    SetAlias(@"AreaActionMenuConfig", 2, @"");
    SetAlias(@"AreaInitialMenuConfig", 2, @"");
    WriteAliasFile();
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"新别1", @"新二", @"看三", @"新四"]);
    CheckInitialBar(area, @{ Hello(1): @"新别1", Hello(2): @"新二", Hello(3): @"看三", Hello(4): @"新四" });
    // No alias is ever written back by the adapter.
    Check([PreferencesDomain[@"AreaActionMenuConfig"][0][@"customName"] isEqual:@"新别1"] &&
          [PreferencesDomain[@"AreaActionMenuConfig"][2][@"customName"] isEqual:@""] &&
          [PreferencesDomain[@"AreaInitialMenuConfig"][3][@"customName"] isEqual:@"别4"],
          "SHELLX aliases are only read, never rewritten");
    // Editing the initial menu's alias now wins for that action and is
    // shown in both bars; the two Hello menus are not independent.
    SetAlias(@"AreaInitialMenuConfig", 3, @"初始专属");
    WriteAliasFile();
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"新别1", @"新二", @"看三", @"初始专属"]);
    CheckInitialBar(area, @{ Hello(1): @"新别1", Hello(2): @"新二", Hello(3): @"看三", Hello(4): @"初始专属" });
    // A temporarily unreadable alias plist is not the same as cleared aliases.
    [[NSFileManager defaultManager] removeItemAtPath:AliasPath error:NULL];
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"新别1", @"新二", @"看三", @"初始专属"]);
    WriteAliasFile();
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"新别1", @"新二", @"看三", @"初始专属"]);
    CheckInitialBar(area, @{ Hello(1): @"新别1", Hello(2): @"新二", Hello(3): @"看三", Hello(4): @"初始专属" });
    // SHELLX restore-defaults removes AreaActionMenuConfig entirely instead of
    // writing empty aliases. That valid empty menu is not an unreadable plist:
    // each action falls back to the initial menu's remaining alias, or to
    // Hello's current name when the initial menu has none.
    [PreferencesDomain removeObjectForKey:@"AreaActionMenuConfig"];
    WriteAliasFile();
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"新别1", @"新二", @"看三", @"初始专属"]);
    CheckInitialBar(area, @{ Hello(1): @"新别1", Hello(2): @"新二", Hello(3): @"看三", Hello(4): @"初始专属" });
    // Restoring the initial menu too leaves no alias anywhere: both bars
    // return to Hello's current names.
    [PreferencesDomain removeObjectForKey:@"AreaInitialMenuConfig"];
    WriteAliasFile();
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    CheckActionBar(area, @[@"看一", @"新二", @"看三", @"新四"]);
    CheckInitialBar(area, @{ Hello(1): @"看一", Hello(2): @"新二", Hello(3): @"看三", Hello(4): @"新四" });
}
static void TestMenuSync(void) {
    Host = @"com.apple.Preferences"; ConfigureSnapshotValid(); InstallNames();
    PreferencesDomain[@"AreaActionMenuConfig"] = MenuRows(@"框选");
    PreferencesDomain[@"AreaInitialMenuConfig"] = MenuRows(@"初始");
    WriteAliasFile();
    FixturePage *actionPage = [NSClassFromString(@"SSMenuOrderController") new];
    FixturePage *initialPage = [NSClassFromString(@"SSMenuOrderController") new];
    actionPage.initialMenuPage = NO;
    initialPage.initialMenuPage = YES;
    InstallItems(actionPage, PreferencesDomain[@"AreaActionMenuConfig"]);
    InstallItems(initialPage, PreferencesDomain[@"AreaInitialMenuConfig"]);
    Appear(actionPage);
    Check([actionPage.tableView.visibleCells[0].textLabel.text isEqual:@"框选1"],
          "action-menu page shows its own alias first");
    Appear(initialPage);
    Check([initialPage.tableView.visibleCells[0].textLabel.text isEqual:@"框选1"] &&
          [initialPage.tableView.visibleCells[1].textLabel.text isEqual:@"框选2"],
          "initial-menu page shares the action menu's display names");
    // Edit only the initial-menu page's action 2 alias. It must win and
    // appear on the action-menu page without editing AreaActionMenuConfig.
    SetItemAlias(initialPage, @"AreaInitialMenuConfig", 1, @"初始新二");
    [initialPage reloadSpecifiers];
    Check([initialPage.tableView.visibleCells[1].textLabel.text isEqual:@"初始新二"],
          "initial-menu page applies its own alias edit immediately");
    Appear(actionPage);
    Check([actionPage.tableView.visibleCells[0].textLabel.text isEqual:@"框选1"] &&
          [actionPage.tableView.visibleCells[1].textLabel.text isEqual:@"初始新二"] &&
          [actionPage.tableView.visibleCells[2].textLabel.text isEqual:@"框选3"],
          "action-menu page shows the alias edited on the initial-menu page");
    // SHELLX restore-defaults on the action-menu page removes its key. The
    // initial menu still has its own aliases, so both pages fall back to them
    // (the initial menu returns to what it showed before the action alias).
    [PreferencesDomain removeObjectForKey:@"AreaActionMenuConfig"];
    WriteAliasFile();
    InstallItems(actionPage, DefaultMenuRows(@"AreaActionMenuConfig"));
    [actionPage reloadSpecifiers];
    Check([actionPage.tableView.visibleCells[0].textLabel.text isEqual:@"初始1"] &&
          [actionPage.tableView.visibleCells[1].textLabel.text isEqual:@"初始新二"] &&
          [actionPage.tableView.visibleCells[2].textLabel.text isEqual:@"初始3"] &&
          [actionPage.tableView.visibleCells[3].textLabel.text isEqual:@"初始4"],
          "restoring the action menu falls back to the initial menu's aliases");
    Appear(initialPage);
    Check([initialPage.tableView.visibleCells[0].textLabel.text isEqual:@"初始1"] &&
          [initialPage.tableView.visibleCells[1].textLabel.text isEqual:@"初始新二"] &&
          [initialPage.tableView.visibleCells[2].textLabel.text isEqual:@"初始3"] &&
          [initialPage.tableView.visibleCells[3].textLabel.text isEqual:@"初始4"],
          "the initial-menu page returns to its own aliases after the action reset");
    // The symmetric reset: removing the initial-menu key leaves the action
    // menu empty too, so both pages show Hello's names.
    [PreferencesDomain removeObjectForKey:@"AreaInitialMenuConfig"];
    WriteAliasFile();
    InstallItems(initialPage, DefaultMenuRows(@"AreaInitialMenuConfig"));
    [initialPage reloadSpecifiers];
    // The fixture's default initial-menu rows are reversed (action 4..1).
    Check([initialPage.tableView.visibleCells[0].textLabel.text isEqual:@"四"] &&
          [initialPage.tableView.visibleCells[1].textLabel.text isEqual:@"三"] &&
          [initialPage.tableView.visibleCells[2].textLabel.text isEqual:@"二"] &&
          [initialPage.tableView.visibleCells[3].textLabel.text isEqual:@"一"],
          "restoring the initial menu falls back to Hello names too");
    Appear(actionPage);
    Check([actionPage.tableView.visibleCells[0].textLabel.text isEqual:@"一"] &&
          [actionPage.tableView.visibleCells[1].textLabel.text isEqual:@"二"],
          "resetting either menu leaves both pages on Hello's names");
    // Reported 1.0.0-36 bug: only the action menu has an alias, then SHELLX
    // restores it to default. The removed key must clear the alias everywhere
    // instead of keeping the stale name on the initial bar.
    PreferencesDomain[@"AreaActionMenuConfig"] = MenuRows(@"框选");
    WriteAliasFile();
    InstallItems(actionPage, PreferencesDomain[@"AreaActionMenuConfig"]);
    [actionPage reloadSpecifiers];
    Check([actionPage.tableView.visibleCells[0].textLabel.text isEqual:@"框选1"],
          "action-menu alias shows again before the reset");
    [PreferencesDomain removeObjectForKey:@"AreaActionMenuConfig"];
    WriteAliasFile();
    InstallItems(actionPage, DefaultMenuRows(@"AreaActionMenuConfig"));
    [actionPage reloadSpecifiers];
    Check([actionPage.tableView.visibleCells[0].textLabel.text isEqual:@"一"] &&
          [actionPage.tableView.visibleCells[1].textLabel.text isEqual:@"二"] &&
          [actionPage.tableView.visibleCells[2].textLabel.text isEqual:@"三"] &&
          [actionPage.tableView.visibleCells[3].textLabel.text isEqual:@"四"],
          "restoring the only alias source returns the action page to Hello names");
    Appear(initialPage);
    Check([initialPage.tableView.visibleCells[0].textLabel.text isEqual:@"四"] &&
          [initialPage.tableView.visibleCells[1].textLabel.text isEqual:@"三"] &&
          [initialPage.tableView.visibleCells[2].textLabel.text isEqual:@"二"] &&
          [initialPage.tableView.visibleCells[3].textLabel.text isEqual:@"一"],
          "restoring the only alias source also returns the initial page to Hello names");
}
static void TestManagerGuards(void) {
    Host = @"com.apple.springboard"; ConfigureOldAliases(); RegisterManager();
    wuqin_shellxhellobridge_installPluginNameRefresh();
    [[NSNotificationCenter defaultCenter] postNotificationName:NSBundleDidLoadNotification object:nil];
    FixtureWindow *area = (FixtureWindow *)[NSClassFromString(@"SSAreaCaptureWindow") new];
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    Check(SyncCalls == 0, "manager ABI or nil/exception guard skips native call");
    Check(PreferencesDomain[@"AreaActionMenuConfig"][1][@"customName"] != nil &&
          PreferencesDomain[@"AreaInitialMenuConfig"][0][@"customName"] != nil,
          "failed native sync preserves user aliases");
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
        Directory = NSTemporaryDirectory();
        Snapshot = [Directory stringByAppendingPathComponent:
                    [NSString stringWithFormat:@"wuqin-names-%d.plist", getpid()]];
        AliasPath = [Directory stringByAppendingPathComponent:@"wuqin-alias-prefs.plist"];
        HelloPath = [Directory stringByAppendingPathComponent:@"wuqin-hello-prefs.plist"];
        StateDomain = [NSMutableDictionary dictionary];
        Host = @"com.apple.Preferences";
        Method bundle = class_getInstanceMethod(NSBundle.class, @selector(bundleIdentifier));
        IMP original = method_setImplementation(bundle, (IMP)FakeBundle);
        Method uptime = class_getInstanceMethod(NSProcessInfo.class, @selector(systemUptime));
        IMP originalUptime = method_setImplementation(uptime, (IMP)FixtureUptime);
        if ([Mode isEqual:@"snapshot"]) TestSnapshotRows();
        else if ([Mode isEqual:@"preferences"]) TestListOrderingAndNil();
        else if ([Mode isEqual:@"springboard"]) TestSpringBoard();
        else if ([Mode isEqual:@"per-action"]) TestPerAction();
        else if ([Mode isEqual:@"menu-sync"]) TestMenuSync();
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
