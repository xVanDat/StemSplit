#import <Foundation/Foundation.h>
#include <onnxruntime_c_api.h>

NS_ASSUME_NONNULL_BEGIN

/// Shared ONNX Runtime C API environment and session helper optimized for iPhone 7 Plus (A10, 3GB RAM).
@interface ORTContext : NSObject

+ (instancetype)sharedContext;

@property (nonatomic, readonly) const OrtApi *api;
@property (nonatomic, readonly) OrtEnv *env;

- (nullable OrtSession *)createSessionWithModelPath:(NSString *)modelPath
                                              error:(NSError * _Nullable * _Nullable)error;

- (void)releaseSession:(nullable OrtSession *)session;

+ (NSError *)errorFromOrtStatus:(nullable OrtStatus *)status api:(const OrtApi *)api;

@end

NS_ASSUME_NONNULL_END
