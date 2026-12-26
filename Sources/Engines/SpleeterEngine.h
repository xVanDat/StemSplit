#import <Foundation/Foundation.h>
#import "StemSeparatorEngine.h"

NS_ASSUME_NONNULL_BEGIN

@interface SpleeterEngine : NSObject <StemSeparatorEngine>

- (instancetype)initWithVocalsModelPath:(NSString *)vocalsPath
                  accompanimentModelPath:(NSString *)accompanimentPath;

@end

NS_ASSUME_NONNULL_END
