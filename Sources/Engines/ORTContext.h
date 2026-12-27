#import <Foundation/Foundation.h>
#include <onnxruntime_c_api.h>

NS_ASSUME_NONNULL_BEGIN

/// Shared ONNX Runtime C API environment and session helper with CoreML Metal GPU acceleration
/// and automatic CPU fallback, optimized for iPhone 7 Plus (A10, 3GB RAM, iOS 15).
@interface ORTContext : NSObject

+ (instancetype)sharedContext;

@property (nonatomic, readonly) const OrtApi *api;
@property (nonatomic, readonly) OrtEnv *env;

/// When YES (default), attaches CoreML Execution Provider targeting Metal GPU (CPUAndGPU).
@property (nonatomic, assign) BOOL useCoreMLGPU;

/// Human-readable backend used by the most recently created session ("Metal GPU" or "CPU").
@property (nonatomic, readonly) NSString *lastBackendName;

- (nullable OrtSession *)createSessionWithModelPath:(NSString *)modelPath
                                              error:(NSError * _Nullable * _Nullable)error;

- (void)releaseSession:(nullable OrtSession *)session;

+ (NSError *)errorFromOrtStatus:(nullable OrtStatus *)status api:(const OrtApi *)api;

@end

NS_ASSUME_NONNULL_END
