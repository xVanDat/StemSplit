#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, StemEngineType) {
    StemEngineTypeSpleeter = 0,
    StemEngineTypeMDXNet   = 1
};

typedef void (^StemProgressBlock)(float progress, NSString *statusText);

@protocol StemSeparatorEngine <NSObject>

@property (nonatomic, readonly) StemEngineType engineType;
@property (nonatomic, readonly) NSString *displayName;

- (BOOL)separateAudioAtURL:(NSURL *)inputURL
            outputVocalURL:(NSURL *)vocalURL
             outputInstURL:(NSURL *)instURL
                  progress:(nullable StemProgressBlock)progressBlock
                cancelFlag:(volatile BOOL *)cancelFlag
                     error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
