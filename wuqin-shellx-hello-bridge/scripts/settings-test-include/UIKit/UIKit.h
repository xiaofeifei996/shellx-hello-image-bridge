#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, UIAlertControllerStyle) {
    UIAlertControllerStyleActionSheet = 0,
    UIAlertControllerStyleAlert = 1,
};
typedef NS_ENUM(NSInteger, UIAlertActionStyle) {
    UIAlertActionStyleDefault = 0,
    UIAlertActionStyleCancel = 1,
    UIAlertActionStyleDestructive = 2,
};
@class UIAlertAction;
typedef void (^UIAlertActionHandler)(UIAlertAction *action);

@interface UIViewController : NSObject
@property (nonatomic, strong, nullable) UIViewController *presentedViewController;
@property (nonatomic) NSUInteger presentationCount;
- (void)presentViewController:(UIViewController *)viewController
                     animated:(BOOL)animated
                   completion:(void (^ _Nullable)(void))completion;
@end

@interface UIAlertAction : NSObject
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, readonly) UIAlertActionStyle style;
+ (instancetype)actionWithTitle:(NSString *)title
                          style:(UIAlertActionStyle)style
                        handler:(void (^ _Nullable)(UIAlertAction *action))handler;
- (void)trigger;
@end

// UIAlertController is registered by the test at runtime. Its implementation
// lives in a separate base class so the fixture can expose deliberately bad
// runtime method encodings without depending on UIKit.
@interface UIAlertController : UIViewController
@property (nonatomic, copy, readonly, nullable) NSString *title;
@property (nonatomic, copy, readonly, nullable) NSString *message;
@property (nonatomic, readonly) UIAlertControllerStyle preferredStyle;
@property (nonatomic, copy, readonly) NSArray<UIAlertAction *> *actions;
+ (instancetype)alertControllerWithTitle:(nullable NSString *)title
                                  message:(nullable NSString *)message
                           preferredStyle:(UIAlertControllerStyle)style;
- (void)addAction:(UIAlertAction *)action;
@end

@interface UIPasteboard : NSObject
@property (nonatomic, copy, nullable) NSString *string;
+ (instancetype)generalPasteboard;
@end

NS_ASSUME_NONNULL_END
