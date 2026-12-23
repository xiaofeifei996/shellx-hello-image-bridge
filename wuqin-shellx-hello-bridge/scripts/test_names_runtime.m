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
#include <pthread.h>

static unsigned Checks, Failures, HookCalls, Opens, SyncCalls, SharedCalls;
static unsigned ListAppears, MenuAppears, Reloads, CellCalls, OriginalReloads;
#define UIApplicationWillEnterForegroundNotification @"WuqinFixtureWillEnterForeground"
#define UIApplicationDidBecomeActiveNotification @"WuqinFixtureBecameActive"
static NSString *Host, *Mode, *Snapshot, *Directory, *Slots, *Menus, *TestSuite;
static NSMutableArray<NSString *> *Events;
static NSMutableArray<NSDictionary *> *Jobs;
static NSMutableDictionary<NSNumber *, NSDictionary *> *Observers;
static double Clock;
static int NextToken;
static BOOL NilPath, NilManager, ThrowManager, NilCell;
static NSString *WuqinFixtureFailNextHook;
static unsigned WuqinFixtureRejectedHooks, WuqinFixtureNotifyFailures;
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
    if (WuqinFixtureNotifyFailures) { WuqinFixtureNotifyFailures--; return 1; }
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
    if ([path hasSuffix:@"cn.zqbb.HelloKbAI.plist"]) return NilPath ? nil : Slots;
    if ([path hasSuffix:@"com.iosdump.screenshotshell.plist"]) return NilPath ? nil : Menus;
    Check([path hasSuffix:@"shellx_plugins.plist"], "snapshot path is native metadata only");
    return NilPath ? nil : Snapshot;
}
static int FixtureOpen(const char *path, int flags, ...) {
    Opens++;
    Check((flags & O_ACCMODE) == O_RDONLY, "snapshot opened read-only");
    Check((flags & O_NOFOLLOW) != 0, "snapshot does not follow symlinks");
    return open(path, flags);
}
void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    if ([NSStringFromSelector(selector) isEqual:WuqinFixtureFailNextHook]) {
        WuqinFixtureFailNextHook = nil; WuqinFixtureRejectedHooks++;
        if (original) *original = NULL;
        return;
    }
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

@implementation UILabel
@end
@implementation UIView
@end
static UIImage *WuqinFixtureStar, *WuqinFixtureNativeIcon;
@implementation UIImage
+ (UIImage *)systemImageNamed:(NSString *)name {
    return [name isEqual:@"sparkles"] ? WuqinFixtureStar : nil;
}
- (void)dealloc { if (_CGImage) CGImageRelease(_CGImage); }
@end
@implementation UIImageView
@end
@interface UIControl (WuqinFixtureBind)
- (void)addTarget:(id)target action:(SEL)action forControlEvents:(UIControlEvents)events;
@end
@implementation UIControl
- (NSArray<NSString *> *)actionsForTarget:(id)target forControlEvent:(UIControlEvents)event {
    (void)target; (void)event; return self.fixtureAction ? @[self.fixtureAction] : @[];
}
- (void)addTarget:(id)target action:(SEL)action forControlEvents:(UIControlEvents)events {
    (void)target; (void)events; self.fixtureAction = NSStringFromSelector(action);
}
@end
@implementation UINavigationController
@end
@implementation UITextField
@end
@implementation UIAlertController
@end
@implementation UIViewController
- (void)presentViewController:(UIViewController *)view animated:(BOOL)animated completion:(void (^)(void))completion {
    self.presentedViewController = view;
    Event(animated ? @"original-animated" : @"original-plain");
    if (completion) completion();
}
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
@property(nonatomic) BOOL isActionMenu, isFloatMenu, isEditorMenu, isMarkMenu;
@property(nonatomic, copy) NSString *pendingEditItemId;
- (void)saveConfig;
@property(nonatomic, strong) UITableView *tableView;
@property(nonatomic, copy) NSArray *items;
@property(nonatomic, strong) NSMutableIndexSet *selection;
@property(nonatomic, strong) UIView *fixtureView;
@property(nonatomic) BOOL visible;
@property(nonatomic, copy) void (^wuqinDuringWillAppear)(void);
- (void)viewWillAppear:(BOOL)animated;
- (void)viewDidAppear:(BOOL)animated;
- (void)viewDidDisappear:(BOOL)animated;
- (void)reloadSpecifiers;
- (NSInteger)ss_flatIndex:(NSIndexPath *)path;
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path;
- (BOOL)isViewLoaded;
- (UIView *)view;
@end
@implementation FixturePage
- (void)saveConfig { Event(@"original-save"); }
- (instancetype)init {
    if ((self = [super init])) {
        _tableView = [UITableView new]; _items = @[];
        _selection = [NSMutableIndexSet indexSetWithIndex:2];
    }
    return self;
}
- (void)viewWillAppear:(BOOL)animated {
    Event(animated ? @"will-animated" : @"will-plain");
    if (self.wuqinDuringWillAppear) self.wuqinDuringWillAppear();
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
static NSMutableArray<UIControl *> *Buttons;
static id FixtureLookup(id area, SEL cmd, NSString *row) {
    (void)cmd; return [row isEqual:@"missing"] ? nil : area;
}
static void NativeReload(id self, SEL command) {
    (void)command; OriginalReloads++; Event(@"native-area-reload");
    if (!Buttons) return;
    [Buttons removeAllObjects];
    // Mixed order, an unrelated button and a failed lookup are intentional.
    for (NSNumber *index in @[@4, @3, @4, @5, @0, @4]) {
        BOOL initial = Buttons.count == 2;
        NSString *row = index.intValue ? [NSString stringWithFormat:@"plugin_cn.zqbb.snapper3.plugin.ai.action.%@", index] : @"missing";
        UIControl *b = [NSClassFromString(initial ? @"SSSquareButton" : @"SSMenuIconTextButton") new];
        b.titleLabel = [UILabel new]; b.titleLabel.text = @"native";
        if (WuqinFixtureNativeIcon) {
            b.iconView = [UIImageView new]; b.iconView.image = WuqinFixtureNativeIcon;
        }
        SEL action = NSSelectorFromString(initial ? @"pluginInitBtnTapped:" : @"pluginActionBtnTapped:");
        if (Buttons.count == 5) action = NSSelectorFromString(@"unrelated:");
        ((id (*)(id, SEL, id))objc_msgSend)(self, NSSelectorFromString(@"pluginForId:"), row);
        [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
        Check([b.fixtureAction isEqual:NSStringFromSelector(action)], "native target binding still runs");
        [Buttons addObject:b];
    }
}
static void RegisterManager(void) {
    Class cls = objc_allocateClassPair(NSObject.class, "SHELLXPluginManager", 0);
    Check(cls != Nil, "manager class allocated");
    class_addMethod(object_getClass(cls), @selector(sharedInstance), (IMP)Shared,
                    [Mode isEqual:@"bad-manager-shared-abi"] ? "i@:" : "@@:");
    class_addMethod(cls, NSSelectorFromString(@"syncPluginsToSettings"), (IMP)Sync,
                    [Mode isEqual:@"bad-manager-sync-abi"] ? "i@:" : "v@:");
    objc_registerClassPair(cls); NativeManager = [cls new];
    Class area = objc_allocateClassPair(NSObject.class, "SSAreaCaptureWindow", 0);
    class_addMethod(area, NSSelectorFromString(@"reloadPluginsUI"), (IMP)NativeReload, "v@:");
    if (Buttons) {
        objc_registerClassPair(objc_allocateClassPair(UIControl.class, "SSSquareButton", 0));
        objc_registerClassPair(objc_allocateClassPair(UIControl.class, "SSMenuIconTextButton", 0));
        class_addMethod(area, NSSelectorFromString(@"pluginForId:"), (IMP)FixtureLookup, "@@:@");
    }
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
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(1)], @"name": @"默认1", @"customName": @"原生别名1" },
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(2)], @"name": @"默认2" },
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(3)], @"name": @"取字" },
        @{ @"id": [@"plugin_" stringByAppendingString:Hello(4)], @"name": @"翻译" },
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
static void CheckLabels(FixturePage *page) {
    Check([page.tableView.visibleCells[0].textLabel.text isEqual:@"原生别名1"], "native customName still wins for action1");
    Check([page.tableView.visibleCells[1].textLabel.text isEqual:@"二"], "action2 receives the native label");
    Check([page.tableView.visibleCells[2].textLabel.text isEqual:@"三"], "action3 receives the native label");
    Check([page.tableView.visibleCells[3].textLabel.text isEqual:@"四"], "action4 receives the native label");
    Check([page.tableView.visibleCells[4].textLabel.text isEqual:@"用户自定义"], "unrelated customName is untouched");
    Check([page.tableView.visibleCells[5].textLabel.text isEqual:@"取字"], "literal 取字 alias and order remain unchanged");
}
static void InstallNames(void) {
    RegisterPage("SSPluginsListController", NO);
    RegisterPage("SSMenuOrderController", NO);
    wuqin_shellxhellobridge_installSettingsNames();
    Check(HookCalls == 6, "list, cell, save, both menu appearances and menu-local presentation install");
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
    Write(@[Row(1, @"更新一"), Row(2, @"更新二"), Row(3, @"更新三"),
            Row(3, @"重复三"), Row(4, @"更新四")]);
    NSUInteger requestsBeforeChangedCompletion = EventCount([@"post:" stringByAppendingString:@WUQIN_SHELLX_METADATA_REQUEST]);
    notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"更新二"], "completion refreshes first visible menu action2");
    Check([secondMenu.tableView.visibleCells[1].textLabel.text isEqual:@"更新二"], "completion refreshes non-first visible menu action2");
    Check([menu.tableView.visibleCells[2].textLabel.text isEqual:@"取字"], "duplicate action3 snapshot rows are rejected");
    Check([menu.tableView.visibleCells[3].textLabel.text isEqual:@"更新四"], "completion refreshes action4 by identifier");
    Advance(3.0);
    Check(EventCount([@"post:" stringByAppendingString:@WUQIN_SHELLX_METADATA_REQUEST]) == requestsBeforeChangedCompletion,
          "changed completion cancels stale retries");
    secondMenu.presentedViewController = [UIViewController new];
    Write(@[Row(2, @"被遮挡")]); notify_post(WUQIN_SHELLX_METADATA_COMPLETED); Advance(0);
    Check([secondMenu.tableView.visibleCells[1].textLabel.text isEqual:@"更新二"], "presented menu rejects completion update");

}
static void TestListOrderingAndNil(void) {
    Host = @"com.apple.Preferences"; ConfigureSnapshotValid(); InstallNames();
    FixturePage *list = [NSClassFromString(@"SSPluginsListController") new];
    NSUInteger before = Opens; Appear(list);
    Check(ListAppears == 1 && Reloads == 1, "list original appear then one native reload");
    Check([Events indexOfObject:@"original-list"] < [Events indexOfObject:@"reload-list"],
          "list original viewDidAppear is called first");
    Check(Opens > before, "list visit reads baseline snapshot");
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
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"二"], "good snapshot is applied before failure");
    Write(@{ @"not": @"an array" }); Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"二"], "invalid plist preserves last good visible name");
    Unlink(); Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"二"], "missing snapshot preserves last good visible name");
    NSMutableData *big = [NSMutableData dataWithLength:(512 * 1024) + 1];
    Check([big writeToFile:Snapshot atomically:YES], "write oversized temporary snapshot");
    Appear(menu);
    Check([menu.tableView.visibleCells[1].textLabel.text isEqual:@"二"], "oversized snapshot preserves last good visible name");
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
    unsigned expected = badList ? 5 : (badMenu ? 1 : 6);
    Check(HookCalls == expected, "incompatible names ABI is rejected without unsafe call");
}
static void WuqinFixturePlist(NSString *path, NSDictionary *dict) {
    NSData *bytes = [NSPropertyListSerialization dataWithPropertyList:dict format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    Check([bytes writeToFile:path atomically:YES], "fixture plist is available");
}
static void WuqinFixtureFirstFrame(void) {
    Host = @"com.apple.Preferences"; InstallNames();
    wuqin_shellxhellobridge_installSettingsNames();
    Class cls = NSClassFromString(@"SSMenuOrderController");
    NSArray *rows = @[
        @{@"id":[@"plugin_" stringByAppendingString:Hello(4)], @"name":@"中英互译", @"customName":@"翻译"},
        @{@"id":@"translate", @"name":@"翻译"},
        @{@"id":[@"plugin_" stringByAppendingString:Hello(1)], @"name":@"问答", @"customName":@"独立"}];
    Write(@[Row(4, @"中英互译"), Row(1, @"问答")]);
    for (NSNumber *action in @[@YES, @NO]) {
        WuqinFixturePlist(Slots, @{@"wantSnapperAction4":@"中英互译"});
        FixturePage *prior = [cls new]; prior.isActionMenu = action.boolValue; prior.items = rows;
        [prior saveConfig];
        WuqinFixturePlist(Slots, @{@"wantSnapperAction4":@"高情商回话"});
        FixturePage *page = [cls new]; page.isActionMenu = action.boolValue; page.items = rows;
        NSIndexPath *zero = [NSIndexPath indexPathWithIndex:0];
        UITableViewCell *early = [page tableView:page.tableView cellForRowAtIndexPath:zero];
        Check([early.textLabel.text isEqual:@"翻译"], "prebuilt offscreen row reproduces the native old alias");
        page.tableView.visibleCells = @[early];
        unsigned opened = Opens, did = MenuAppears;
        NSUInteger posts = EventCount(@"post:" WUQIN_SHELLX_METADATA_REQUEST);
        __weak FixturePage *weakPage = page;
        __block unsigned calls = 0;
        page.wuqinDuringWillAppear = ^{
            FixturePage *p = weakPage;
            calls++;
            Check(!p.view.window && MenuAppears == did, "no window or did-appear needed");
            Check([early.textLabel.text isEqual:@"高情商回话"], "prebuilt label correct before transition");
            NSArray *expected = @[@"高情商回话", @"翻译", @"独立"];
            unsigned afterRead = Opens;
            for (NSUInteger i = 0; i < expected.count; i++) {
                UITableViewCell *cell = [p tableView:p.tableView cellForRowAtIndexPath:[NSIndexPath indexPathWithIndex:i]];
                Check([cell.textLabel.text isEqual:expected[i]], "first returned titles separate plugin, built-in and live alias");
            }
            Check(Opens == afterRead, "no disk access per returned cell");
        };
        [page viewWillAppear:YES]; page.wuqinDuringWillAppear = nil;
        Check(calls == 1 && [Events.lastObject isEqual:@"will-animated"], "original appearance called once, preserving animation");
        Check(!Jobs.count && Opens == opened + 2 && EventCount(@"post:" WUQIN_SHELLX_METADATA_REQUEST) == posts,
              "one bounded pair of reads, no requests or timers before transition");
        Advance(0.3);
        Check([early.textLabel.text isEqual:@"高情商回话"], "correct during transition without any notification");
        Appear(page);
        Check([early.textLabel.text isEqual:@"高情商回话"] && MenuAppears == did + 1, "no end-of-transition change");
        WuqinFixturePlist(Slots, @{@"wantSnapperAction4":@"纠错润色"});
        opened = Opens;
        [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationWillEnterForegroundNotification object:nil];
        Check(Opens == opened + 2 && [early.textLabel.text isEqual:@"纠错润色"], "visible page refreshes once before becoming active");
        [page viewDidDisappear:YES]; Advance(3);
        WuqinFixturePlist(Slots, @{@"wantSnapperAction4":@"中英互译"});
        opened = Opens;
        [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationWillEnterForegroundNotification object:nil];
        Check(Opens == opened && [early.textLabel.text isEqual:@"纠错润色"], "hidden page does not refresh");
        [page viewWillAppear:NO];
        Check([early.textLabel.text isEqual:@"中英互译"] && [Events.lastObject isEqual:@"will-plain"], "reentry does not revive old alias");
        Check([page.items[0][@"customName"] isEqual:@"翻译"] && page.selection.firstIndex == 2, "native alias and selection preserved");
    }
    FixturePage *other = [cls new]; other.isEditorMenu = YES; other.items = rows;
    unsigned opened = Opens; [other viewWillAppear:NO];
    Check(Opens == opened && [Events.lastObject isEqual:@"will-plain"], "editor menu bypasses preparation");
}

static void WuqinFixtureBadWillABI(void) {
    RegisterPage("SSPluginsListController", NO);
    Class cls = RegisterPage("SSMenuOrderController", NO);
    class_addMethod(cls, @selector(viewWillAppear:), (IMP)Sync, "i@:i");
    wuqin_shellxhellobridge_installSettingsNames();
    Check(HookCalls == 5 && !WuqinShellXSettingsNamesMenuWillAppear, "incompatible early hook skipped independently");
    ConfigureSnapshotValid(); FixturePage *page = [cls new]; ConfigureItems(page); Appear(page); CheckLabels(page);
}

static UIImage *WuqinFixtureMask(int index) {
    CGContextRef ctx = CGBitmapContextCreate(NULL, 16, 16, 8, 16, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    Check(ctx != NULL, "fixture alpha context created");
    uint8_t *a = CGBitmapContextGetData(ctx);
    memset(a, index < 0 ? 255 : 0, 256);
    if (index >= 0) {
        for (int i = 0; i < 60; i++)
            a[(5 + i / 10) * 16 + 3 + i % 10] = WuqinMenuTextMasks[index][i];
        a[100] += 2; // tolerate a small, nonzero resampling difference
    }
    UIImage *img = [UIImage new];
    img.CGImage = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    Check(img.CGImage != NULL, "fixture bitmap created");
    return img;
}
static void WuqinFixtureIcons(void) {
    Host = @"com.apple.springboard"; Buttons = [NSMutableArray array]; RegisterManager();
    wuqin_shellxhellobridge_installPluginNameRefresh();
    id area = [NSClassFromString(@"SSAreaCaptureWindow") new];
    void (^rebuild)(void) = ^{ ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI")); };
    NSString *four = [@"plugin_" stringByAppendingString:Hello(4)];
    NSString *three = [@"plugin_" stringByAppendingString:Hello(3)];
    NSDictionary *plain = @{@"id":four};
    WuqinFixturePlist(Slots, @{@"wantSnapperAction4":@"A", @"wantSnapperAction3":@"B"});
    WuqinFixturePlist(Menus, @{@"AreaInitialMenuConfig":@[plain],
                               @"AreaActionMenuConfig":@[@{@"id":three, @"customSFSymbol":@"heart"},plain]});
    WuqinFixtureStar = [UIImage new]; WuqinFixtureStar.symbolImage = YES;
    for (int k = 0; k < 4; k++) {
        WuqinFixtureNativeIcon = WuqinFixtureMask(k); rebuild();
        Check(Buttons[0].iconView.image == WuqinFixtureStar && Buttons[2].iconView.image == WuqinFixtureStar,
              "all four known masks work on either bar regardless of slot");
        Check([Buttons[0].titleLabel.text isEqual:@"A"] && [Buttons[1].titleLabel.text isEqual:@"B"],
              "image change preserves title resolution");
        Check(Buttons[1].iconView.image == WuqinFixtureNativeIcon, "SF override wins even if image matches");
        for (NSUInteger i = 3; i < 6; i++) Check(Buttons[i].iconView.image == WuqinFixtureNativeIcon,
              "unrecognized ID, lookup or target stays native");
    }
    WuqinFixtureNativeIcon.symbolImage = YES; rebuild();
    Check(Buttons[0].iconView.image == WuqinFixtureNativeIcon, "symbol with matching pixels stays native");
    WuqinFixtureNativeIcon = WuqinFixtureMask(-1); rebuild();
    Check(Buttons[0].iconView.image == WuqinFixtureNativeIcon, "ordinary bitmap preserved");
    WuqinFixtureNativeIcon = WuqinFixtureMask(3);
    WuqinFixturePlist(Menus, @{@"AreaInitialMenuConfig":@[@{@"id":four, @"customIconPath":@"file.png"}],
                               @"AreaActionMenuConfig":@[plain]});
    rebuild();
    Check(Buttons[0].iconView.image == WuqinFixtureStar && Buttons[2].iconView.image == WuqinFixtureNativeIcon,
          "return to fallback; independent file override in initial bar");
    Check(Buttons[1].iconView.image == WuqinFixtureNativeIcon, "missing row stays native");
    WuqinFixtureStar = nil; rebuild();
    Check(Buttons[0].iconView.image == WuqinFixtureNativeIcon, "unavailable sparkles stays native");
    WuqinFixtureStar = [UIImage new];
    WuqinFixturePlist(Menus, @{@"AreaActionMenuConfig":@[plain,plain]}); rebuild();
    Check(Buttons[0].iconView.image == WuqinFixtureNativeIcon, "ambiguous ID stays native");
}
static void WuqinFixtureFollow(void) {
    Host = @"com.apple.Preferences"; InstallNames();
    Write(@[Row(4, @"旧缓存"), Row(3, @"取字")]);
    WuqinFixturePlist(Slots, @{@"wantSnapperAction4":@"中英互译", @"wantSnapperAction3":@"识字"});
    FixturePage *menu = [NSClassFromString(@"SSMenuOrderController") new];
    menu.isActionMenu = YES;
    NSString *four = [@"plugin_" stringByAppendingString:Hello(4)];
    NSString *three = [@"plugin_" stringByAppendingString:Hello(3)];
    menu.items = @[@{@"id":four, @"name":@"旧缓存"}, @{@"id":three, @"customName":@"独立"}];
    UITableViewCell *cell = [UITableViewCell new]; menu.tableView.visibleCells = @[cell]; Appear(menu);
    Check([cell.textLabel.text isEqual:@"中英互译"], "current Hello slot overrides stale snapshot");
    menu.presentedViewController = [UIViewController new];
    menu.items = @[@{@"id":four, @"customName":@"翻译"}, menu.items[1]];
    [menu saveConfig];
    Check(EventCount(@"original-save") == 1, "native save is kept exactly once");
    cell = [menu tableView:menu.tableView cellForRowAtIndexPath:[NSIndexPath indexPathWithIndex:0]];
    menu.tableView.visibleCells = @[cell]; menu.presentedViewController = nil;
    Check([cell.textLabel.text isEqual:@"翻译"], "new SHELLX alias wins during table rebuild");
    WuqinFixturePlist(Menus, @{@"AreaActionMenuConfig":menu.items, @"AreaInitialMenuConfig":@[@{@"id":four, @"customName":@"首栏"}]});
    Buttons = [NSMutableArray array]; Host = @"com.apple.springboard"; RegisterManager();
    wuqin_shellxhellobridge_installPluginNameRefresh();
    id area = [NSClassFromString(@"SSAreaCaptureWindow") new];
    void (^rebuild)(void) = ^{ ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI")); };
    rebuild();
    Check([Buttons[0].titleLabel.text isEqual:@"翻译"] && [Buttons[2].titleLabel.text isEqual:@"首栏"], "independent aliases across mixed-order targets");
    WuqinFixturePlist(Slots, @{@"wantSnapperAction4":@"图片解说", @"wantSnapperAction3":@"识字"});
    [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    Check([cell.textLabel.text isEqual:@"图片解说"], "Hello rename after alias refreshes still-visible settings");
    rebuild();
    Check([Buttons[0].titleLabel.text isEqual:@"图片解说"] && [Buttons[2].titleLabel.text isEqual:@"图片解说"], "new Hello title replaces stale aliases on both bars");
    Check([Buttons[1].titleLabel.text isEqual:@"独立"], "another action retains its own alias");
    for (NSUInteger i = 3; i < 6; i++) Check([Buttons[i].titleLabel.text isEqual:@"native"], "unrelated or missing identity stays native");
    WuqinFixturePlist(Slots, @{@"wantSnapperAction4":@"中英互译", @"wantSnapperAction3":@"识字"});
    Appear(menu);
    Check([cell.textLabel.text isEqual:@"中英互译"], "old alias does not revive after cycling back");
    menu.items = @[@{@"id":four, @"customName":@"新别名"}, menu.items[1]]; [menu saveConfig]; Appear(menu);
    Check([cell.textLabel.text isEqual:@"新别名"], "another SHELLX edit wins again");
    unlink(Slots.fileSystemRepresentation); Appear(menu);
    Check([cell.textLabel.text isEqual:@"新别名"], "transient slot failure cannot retire alias due to stale snapshot");
    WuqinFixturePlist(Slots, @{@"wantSnapperAction4":@"重置后"});
    menu.items = @[@{@"id":four}, menu.items[1]]; [menu saveConfig]; Appear(menu);
    Check([cell.textLabel.text isEqual:@"重置后"], "clearing the alias follows Hello");
    for (NSUInteger i=1; i<=4; i++) {
        NSString *row = [@"plugin_" stringByAppendingString:Hello(i)];
        NSArray *items = @[@{@"id":row, @"customName":@"本地"}];
        NSDictionary *before = wuqin_shellxsettingsnames_resolve(@{Hello(i):@"A"},items,@"fixture",nil);
        NSDictionary *after = wuqin_shellxsettingsnames_resolve(@{Hello(i):@"B"},items,@"fixture",nil);
        Check([before[row] isEqual:@"本地"] && [after[row] isEqual:@"B"], "same rule for each full action ID");
    }
}
static void WuqinFixtureDialogABI(void) {
    Host = @"com.apple.Preferences";
    RegisterPage("SSPluginsListController", NO);
    Class menu = RegisterPage("SSMenuOrderController", NO);
    SEL selector = [Mode isEqual:@"bad-item-abi"] ? @selector(pendingEditItemId) :
        @selector(presentViewController:animated:completion:);
    Check(class_addMethod(menu, selector, (IMP)Sync, "v@:"), "supply incompatible optional interface");
    wuqin_shellxhellobridge_installSettingsNames();
    Check(HookCalls == 5 && !WuqinShellXSettingsNamesPresent && WuqinShellXSettingsNamesMenuAppear,
          "unsupported dialog skips only the extra presentation hook");
}

static void WuqinFixtureDialogs(FixturePage *page, NSString *native, NSString *expected) {
    unsigned reads = Opens;
    NSUInteger saves = EventCount(@"original-save"), animations = EventCount(@"original-animated");
    NSArray *items = page.items;
    __block unsigned completed = 0;
    UIAlertController *sheet = [UIAlertController new];
    sheet.preferredStyle = UIAlertControllerStyleActionSheet;
    sheet.title = @"自定义"; sheet.message = [@"当前: " stringByAppendingString:native];
    [page presentViewController:sheet animated:YES completion:^{ completed++; }];
    Check(page.presentedViewController == sheet && [sheet.message isEqual:[@"当前: " stringByAppendingString:expected]],
          "sheet uses selected row display name, not another row sharing its alias");
    page.presentedViewController = nil;
    UIAlertController *prompt = [UIAlertController new];
    prompt.title = @"重命名"; prompt.preferredStyle = UIAlertControllerStyleAlert;
    UITextField *field = [UITextField new]; field.text = native; prompt.textFields = @[field];
    [page presentViewController:prompt animated:YES completion:^{ completed++; }];
    Check(page.presentedViewController == prompt && [field.text isEqual:expected], "rename prefill agrees with sheet");
    page.presentedViewController = nil; // cancel
    Check(completed == 2 && EventCount(@"original-animated") == animations + 2, "forward each presentation once");
    Check(page.items == items && Opens == reads && EventCount(@"original-save") == saves,
          "present/cancel has no preference IO or item replacement");
}

// Mirror SHELLX 11.3, including a mutable copy even when the alias is unchanged.
static UITextField *WuqinFixtureTypeOldName(FixturePage *page) {
    UIAlertController *prompt = [UIAlertController new];
    prompt.title = @"重命名"; prompt.preferredStyle = UIAlertControllerStyleAlert;
    UITextField *input = [UITextField new]; input.text = page.items[0][@"customName"];
    prompt.textFields = @[input];
    [page presentViewController:prompt animated:YES completion:nil];
    Check([input.text isEqual:@"中英互译"], "retired alias does not leak into prefill");
    input.text = @"翻译";
    return input;
}

static NSString *WuqinFixtureCellTitle(FixturePage *page, NSUInteger index) {
    return [page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathWithIndex:index]].textLabel.text;
}

static void WuqinFixtureResubmit(void) {
    Host = @"com.apple.Preferences"; InstallNames();
    Write(@[Row(4, @"旧快照")]);
    NSString *four = [@"plugin_" stringByAppendingString:Hello(4)];
    NSString *other = [@"plugin_" stringByAppendingString:Hello(2)];
    NSDictionary *a = @{@"wantSnapperAction4":@"中英互译", @"wantSnapperAction2":@"原动作"};
    NSDictionary *b = @{@"wantSnapperAction4":@"高情商回话", @"wantSnapperAction2":@"其他动作"};
    for (NSNumber *action in @[@YES, @NO]) {
        [WuqinShellXSettingsNamesState removePersistentDomainForName:TestSuite];
        FixturePage *menu = [NSClassFromString(@"SSMenuOrderController") new];
        menu.isActionMenu = action.boolValue;
        menu.pendingEditItemId = four;
        WuqinFixturePlist(Slots, a);
        menu.items = @[@{@"id":four, @"customName":@"翻译"}, @{@"id":other, @"customName":@"翻译"}];
        [menu saveConfig]; Appear(menu);
        Check([WuqinFixtureCellTitle(menu,0) isEqual:@"翻译"], "first alias works");
        WuqinFixturePlist(Menus, @{@"AreaActionMenuConfig":menu.items, @"AreaInitialMenuConfig":menu.items});
        (void)wuqin_shellxsettingsnames_bars();
        WuqinFixturePlist(Slots, b); Appear(menu);
        Check([WuqinFixtureCellTitle(menu,0) isEqual:@"高情商回话"], "intermediate Hello action wins");
        (void)wuqin_shellxsettingsnames_bars();
        WuqinFixturePlist(Slots, a); Appear(menu);
        Check([WuqinFixtureCellTitle(menu,0) isEqual:@"中英互译"], "returning does not auto-restore alias");

        UITextField *cancelled = WuqinFixtureTypeOldName(menu);
        menu.presentedViewController = nil;
        menu.items = @[menu.items[1], menu.items[0]]; [menu saveConfig];
        Check([cancelled.text isEqual:@"翻译"] && [WuqinFixtureCellTitle(menu,1) isEqual:@"中英互译"],
              "cancel followed by reorder cannot re-enable alias");
        menu.items = @[menu.items[1], menu.items[0]];
        cancelled = WuqinFixtureTypeOldName(menu);
        menu.presentedViewController = nil;
        NSMutableDictionary *icon = [menu.items[0] mutableCopy]; icon[@"customSFSymbol"] = @"globe";
        menu.items = @[icon, menu.items[1]]; [menu saveConfig];
        Check([cancelled.text isEqual:@"翻译"] && [WuqinFixtureCellTitle(menu,0) isEqual:@"中英互译"],
              "cancel followed by icon edit does not count, even with live field");
        menu.items = @[[icon mutableCopy], menu.items[1]]; [menu saveConfig];
        Check([WuqinFixtureCellTitle(menu,0) isEqual:@"中英互译"], "no leftover edit on subsequent equal copy");

        UITextField *input = WuqinFixtureTypeOldName(menu);
        if (action.boolValue) menu.presentedViewController = nil;
        NSMutableDictionary *copy = [menu.items[0] mutableCopy]; copy[@"customName"] = input.text;
        Check(copy != menu.items[0] && [copy isEqual:menu.items[0]], "identical row value but new native object");
        menu.items = @[copy, menu.items[1]];
        NSUInteger saves = EventCount(@"original-save"); [menu saveConfig];
        Check(EventCount(@"original-save") == saves + 1 && [input.text isEqual:@"翻译"], "confirm uses one native save");
        Check([WuqinFixtureCellTitle(menu,0) isEqual:@"翻译"], "same alias re-enabled immediately on confirmation");
        Check([WuqinFixtureCellTitle(menu,1) isEqual:@"原动作"], "same alias on a different ID remains retired");
        menu.presentedViewController = nil; Appear(menu);
        WuqinFixtureDialogs(menu, @"翻译", @"翻译");
        Check([WuqinFixtureCellTitle(menu,0) isEqual:@"翻译"], "confirmed alias persists on re-entry");
        WuqinFixturePlist(Menus, @{@"AreaActionMenuConfig":menu.items, @"AreaInitialMenuConfig":menu.items});
        NSArray *bars = wuqin_shellxsettingsnames_bars(); NSUInteger which = action.boolValue ? 1 : 0;
        Check([bars[which][four][@"title"] isEqual:@"翻译"] && [bars[1-which][four][@"title"] isEqual:@"中英互译"],
              "same-ID alias reappears only on edited screenshot bar");
        Check([menu.items[0][@"customSFSymbol"] isEqual:@"globe"], "native symbol survives re-submission");
        WuqinFixturePlist(Slots, b); Appear(menu);
        Check([WuqinFixtureCellTitle(menu,0) isEqual:@"高情商回话"], "next Hello change wins again");
        copy = [menu.items[0] mutableCopy]; copy[@"customName"] = @"哈哈";
        menu.items = @[copy, menu.items[1]]; [menu saveConfig];
        Check([WuqinFixtureCellTitle(menu,0) isEqual:@"哈哈"], "different alias still works normally");
    }
}

static void WuqinFixtureDialogFollow(void) {
    Host = @"com.apple.Preferences"; InstallNames();
    wuqin_shellxhellobridge_installSettingsNames();
    Check(HookCalls == 6, "repeated installation does not stack menu hooks");
    Write(@[Row(4, @"旧快照")]);
    for (NSNumber *action in @[@YES, @NO]) {
        FixturePage *menu = [NSClassFromString(@"SSMenuOrderController") new];
        menu.isActionMenu = action.boolValue;
        NSMutableArray *rows = [NSMutableArray array];
        for (NSNumber *i in @[@4, @1, @3, @2, @5]) {
            NSString *rowID = [@"plugin_" stringByAppendingString:Hello(i.unsignedIntegerValue)];
            [rows addObject:@{@"id":rowID, @"name":@"原名", @"customName":@"翻译", @"customSFSymbol":@"globe"}];
        }
        menu.items = rows;
        WuqinFixturePlist(Slots, @{@"wantSnapperAction1":@"一", @"wantSnapperAction2":@"二",
                                  @"wantSnapperAction3":@"三", @"wantSnapperAction4":@"中英互译"});
        [menu saveConfig]; Appear(menu);
        menu.pendingEditItemId = rows[0][@"id"];
        WuqinFixtureDialogs(menu, @"翻译", @"翻译");
        WuqinFixturePlist(Slots, @{@"wantSnapperAction1":@"A", @"wantSnapperAction2":@"B",
                                  @"wantSnapperAction3":@"C", @"wantSnapperAction4":@"新动作"});
        Appear(menu);
        NSArray *expected = @[@"新动作", @"A", @"C", @"B", @"翻译"];
        for (NSUInteger index = 0; index < rows.count; index++) {
            menu.pendingEditItemId = rows[index][@"id"];
            UITableViewCell *cell = [menu tableView:menu.tableView cellForRowAtIndexPath:[NSIndexPath indexPathWithIndex:index]];
            Check([cell.textLabel.text isEqual:expected[index]], "list position independent of action number");
            WuqinFixtureDialogs(menu, @"翻译", expected[index]);
        }
        menu.pendingEditItemId = rows[0][@"id"];
        WuqinFixtureDialogs(menu, @"其他提示", @"其他提示");
        menu.isFloatMenu = YES; WuqinFixtureDialogs(menu, @"翻译", @"翻译"); menu.isFloatMenu = NO;
        menu.items = [rows arrayByAddingObject:rows[0]]; WuqinFixtureDialogs(menu, @"翻译", @"翻译");
        menu.items = @[]; WuqinFixtureDialogs(menu, @"翻译", @"翻译");
        menu.items = rows;
        Check([menu.items[0][@"customName"] isEqual:@"翻译"] && [menu.items[0][@"customSFSymbol"] isEqual:@"globe"],
              "retired native alias and icon are not modified");
        UIAlertController *other = [UIAlertController new]; other.title = @"其他"; other.message = @"当前: 翻译";
        [menu presentViewController:other animated:NO completion:nil];
        Check([other.message isEqual:@"当前: 翻译"] && [Events.lastObject isEqual:@"original-plain"], "other sheets unaffected");
        menu.presentedViewController = nil;
        rows[0] = @{@"id":menu.pendingEditItemId, @"customName":@"又改名"}; menu.items = rows;
        [menu saveConfig]; WuqinFixtureDialogs(menu, @"又改名", @"又改名");
        rows[0] = @{@"id":menu.pendingEditItemId, @"name":@"旧快照"}; menu.items = rows;
        [menu saveConfig]; WuqinFixtureDialogs(menu, @"旧快照", @"新动作");
    }
}

static void WuqinFixtureInstallReadiness(BOOL names) {
    if (names) {
        Host = @"com.apple.Preferences";
        RegisterPage("SSPluginsListController", NO); RegisterPage("SSMenuOrderController", NO);
        WuqinFixtureFailNextHook = @"saveConfig"; WuqinFixtureNotifyFailures = 2;
        Check(!wuqin_shellxhellobridge_installSettingsNames(), "missing save hook is not name readiness");
        Check(!WuqinShellXSettingsNamesSave && WuqinShellXSettingsNamesMenuAppear &&
              WuqinShellXSettingsNamesBundleObserver, "keep working hooks and observer on partial name install");
        unsigned hooks = HookCalls;
        Check(!wuqin_shellxhellobridge_installSettingsNames(), "completion-notify failure remains pending after hook repair");
        Check(HookCalls == hooks + 1 && WuqinShellXSettingsNamesSave &&
              WuqinShellXSettingsNamesBundleObserver, "repair only save hook without stacking appear hooks");
        hooks = HookCalls;
        Check(wuqin_shellxhellobridge_installSettingsNames(), "all required name hooks and notification are ready");
        Check(!WuqinShellXSettingsNamesBundleObserver, "remove name loading observer only after full readiness");
        Check(wuqin_shellxhellobridge_installSettingsNames() && HookCalls == hooks,
              "fully ready names do not stack hooks");
    } else {
        Host = @"com.apple.springboard"; RegisterManager(); WuqinFixtureNotifyFailures = 3;
        Check(!wuqin_shellxhellobridge_installPluginNameRefresh(), "reload alone is not complete menu readiness");
        Check(HookCalls == 1 && WuqinMenuRefreshBundleObserver, "wait for late lookup and button classes");
        Class area = NSClassFromString(@"SSAreaCaptureWindow");
        class_addMethod(area, NSSelectorFromString(@"pluginForId:"), (IMP)FixtureLookup, "@@:@");
        objc_registerClassPair(objc_allocateClassPair(UIControl.class, "SSSquareButton", 0));
        objc_registerClassPair(objc_allocateClassPair(UIControl.class, "SSMenuIconTextButton", 0));
        WuqinFixtureFailNextHook = @"addTarget:action:forControlEvents:";
        Check(!wuqin_shellxhellobridge_installPluginNameRefresh(), "one rejected button hook keeps menu pending");
        Check(HookCalls == 2 && WuqinMenuRefreshBundleObserver, "preserve reload and accepted button hook");
        Check(!wuqin_shellxhellobridge_installPluginNameRefresh(), "notification failure keeps repaired menu pending");
        Check(HookCalls == 4 && WuqinMenuRefreshBundleObserver, "repair missing button and lookup once");
        Check(wuqin_shellxhellobridge_installPluginNameRefresh(), "menu ready after all hooks and notification succeed");
        Check(!WuqinMenuRefreshBundleObserver, "remove menu observer only after full readiness");
        Check(wuqin_shellxhellobridge_installPluginNameRefresh() && HookCalls == 4,
              "fully ready menu does not stack hooks");
    }
    Check(WuqinFixtureRejectedHooks == 1 && WuqinFixtureNotifyFailures == 0,
          "transient failure paths actually exercised");
}

static void TestSpringBoard(void) {
    Host = @"com.apple.springboard"; RegisterManager();
    wuqin_shellxhellobridge_installPluginNameRefresh();
    [[NSNotificationCenter defaultCenter] postNotificationName:NSBundleDidLoadNotification object:nil];
    Check(HookCalls == 1, "SpringBoard reload hook installs with valid ABI");
    id area = [NSClassFromString(@"SSAreaCaptureWindow") new];
    ((void (*)(id, SEL))objc_msgSend)(area, NSSelectorFromString(@"reloadPluginsUI"));
    Check(SyncCalls == 1 && OriginalReloads == 1, "native sync precedes original area reload");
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
        Observers = [NSMutableDictionary dictionary]; Directory = NSTemporaryDirectory();
        Snapshot = [Directory stringByAppendingPathComponent:
                    [NSString stringWithFormat:@"wuqin-names-%d.plist", getpid()]];
        Host = @"com.apple.Preferences";
        Slots = [Snapshot stringByAppendingString:@".hello"]; Menus = [Snapshot stringByAppendingString:@".menus"];
        TestSuite = [@"com.wuqin.fixture." stringByAppendingString:NSUUID.UUID.UUIDString];
        WuqinShellXSettingsNamesState = [[NSUserDefaults alloc] initWithSuiteName:TestSuite];
        Method bundle = class_getInstanceMethod(NSBundle.class, @selector(bundleIdentifier));
        IMP original = method_setImplementation(bundle, (IMP)FakeBundle);
        Method uptime = class_getInstanceMethod(NSProcessInfo.class, @selector(systemUptime));
        IMP originalUptime = method_setImplementation(uptime, (IMP)FixtureUptime);
        if ([Mode isEqual:@"snapshot"]) TestSnapshotRows();
        else if ([Mode isEqual:@"preferences"]) TestListOrderingAndNil();
        else if ([Mode isEqual:@"first-frame"]) WuqinFixtureFirstFrame();
        else if ([Mode isEqual:@"bad-will-abi"]) WuqinFixtureBadWillABI();
        else if ([Mode isEqual:@"alias-follow"]) WuqinFixtureFollow();
        else if ([Mode isEqual:@"alias-resubmit"]) WuqinFixtureResubmit();
        else if ([Mode isEqual:@"icon-follow"]) WuqinFixtureIcons();
        else if ([Mode isEqual:@"dialog-follow"]) WuqinFixtureDialogFollow();
        else if ([Mode isEqual:@"bad-dialog-abi"] || [Mode isEqual:@"bad-item-abi"]) WuqinFixtureDialogABI();
        else if ([Mode isEqual:@"names-readiness"]) WuqinFixtureInstallReadiness(YES);
        else if ([Mode isEqual:@"menu-readiness"]) WuqinFixtureInstallReadiness(NO);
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
        unlink(Slots.fileSystemRepresentation); unlink(Menus.fileSystemRepresentation);
        [WuqinShellXSettingsNamesState removePersistentDomainForName:TestSuite];
        if (Failures) { fprintf(stderr, "FAIL names host runtime %s: %u/%u assertions failed\n", Mode.UTF8String, Failures, Checks); return 1; }
        printf("PASS names host runtime %s: %u assertions (mock Foundation/UIKit/Substrate/notify; not iOS)\n", Mode.UTF8String, Checks);
    }
    return 0;
}
