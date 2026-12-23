#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

@interface UILabel : NSObject
@property(nonatomic, copy, nullable) NSString *text;
@end

@class UIViewController;
@interface UIView : NSObject
@property(nonatomic, weak, nullable) id window;
@property(nonatomic) BOOL hidden;
@end

typedef NS_OPTIONS(NSUInteger, UIControlEvents) {
    UIControlEventTouchUpInside = 1UL << 6,
};
@interface UIImage : NSObject
@property(nonatomic, assign, nullable) CGImageRef CGImage;
@property(nonatomic, getter=isSymbolImage) BOOL symbolImage;
+ (nullable UIImage *)systemImageNamed:(NSString *)name;
@end
@interface UIImageView : UIView
@property(nonatomic, strong, nullable) UIImage *image;
@end
@interface UIControl : UIView
@property(nonatomic, strong, nullable) UIImageView *iconView;
@property(nonatomic, copy) NSString *fixtureAction;
@property(nonatomic, copy, nullable) NSString *fixtureIdentifier;
@property(nonatomic, strong) UILabel *titleLabel;
- (NSArray<NSString *> *)actionsForTarget:(id)target forControlEvent:(UIControlEvents)event;
@end

@interface UINavigationController : NSObject
@property(nonatomic, weak, nullable) UIViewController *topViewController;
@end
@interface UIViewController : NSObject
@property(nonatomic, strong, nullable) UIViewController *presentedViewController;
@property(nonatomic, readonly, getter=isViewLoaded) BOOL viewLoaded;
@property(nonatomic, strong, readonly) UIView *view;
@property(nonatomic, strong, nullable) UINavigationController *navigationController;
- (void)presentViewController:(UIViewController *)view animated:(BOOL)animated completion:(void (^ _Nullable)(void))completion;
@end

typedef NS_ENUM(NSInteger, UIAlertControllerStyle) {
    UIAlertControllerStyleActionSheet = 0, UIAlertControllerStyleAlert = 1,
};
@interface UITextField : NSObject
@property(nonatomic, copy, nullable) NSString *text;
@end
@interface UIAlertController : UIViewController
@property(nonatomic) UIAlertControllerStyle preferredStyle;
@property(nonatomic, copy, nullable) NSString *title;
@property(nonatomic, copy, nullable) NSString *message;
@property(nonatomic, copy, nullable) NSArray<UITextField *> *textFields;
@end

@interface UITableViewCell : NSObject
@property(nonatomic, strong, readonly) UILabel *textLabel;
@end

@interface UITableView : NSObject
@property(nonatomic, copy) NSArray<UITableViewCell *> *visibleCells;
- (NSIndexPath *)indexPathForCell:(UITableViewCell *)cell;
@end

NS_ASSUME_NONNULL_END
