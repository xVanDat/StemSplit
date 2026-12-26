#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface ModelManagerViewController : UIViewController
@property (nonatomic, copy, nullable) void (^onModelsChanged)(void);
@end

NS_ASSUME_NONNULL_END
