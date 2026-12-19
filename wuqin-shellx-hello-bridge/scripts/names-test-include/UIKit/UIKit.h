#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface UILabel : NSObject
@property(nonatomic, copy, nullable) NSString *text;
@end

@class UIViewController;
@interface UIView : NSObject
@property(nonatomic, weak, nullable) id window;
@end
@interface UINavigationController : NSObject
@property(nonatomic, weak, nullable) UIViewController *topViewController;
@end
@interface UIViewController : NSObject
@property(nonatomic, strong, nullable) UIViewController *presentedViewController;
@property(nonatomic, readonly, getter=isViewLoaded) BOOL viewLoaded;
@property(nonatomic, strong, readonly) UIView *view;
@property(nonatomic, strong, nullable) UINavigationController *navigationController;
@end

@interface UITableViewCell : NSObject
@property(nonatomic, strong, readonly) UILabel *textLabel;
@end

@interface UITableView : NSObject
@property(nonatomic, copy) NSArray<UITableViewCell *> *visibleCells;
- (NSIndexPath *)indexPathForCell:(UITableViewCell *)cell;
@end

NS_ASSUME_NONNULL_END
