#import <Foundation/Foundation.h>
#include <onnxruntime_c_api.h>

NS_ASSUME_NONNULL_BEGIN

/// Shared ONNX Runtime C API environment and session helper with CoreML Metal GPU acceleration
/// (tries MLProgram -> NeuralNetwork -> Default CoreML -> CPU) and diagnostics.
@interface ORTContext : NSObject

+ (instancetype)sharedContext;

@property (nonatomic, readonly) const OrtApi *api;
@property (nonatomic, readonly) OrtEnv *env;

/// When YES (default), attaches CoreML Execution Provider targeting Metal GPU (CPUAndGPU).
@property (nonatomic, assign) BOOL useCoreMLGPU;

/// Human-readable backend used by the most recently created session ("Metal GPU (MLProgram)", "Metal GPU (NN)", or "CPU").
@property (nonatomic, readonly) NSString *lastBackendName;

/// If CoreML was enabled but fell back to CPU, contains the exact ONNX Runtime error reason.
@property (nonatomic, readonly, nullable) NSString *lastFallbackReason;

- (nullable OrtSession *)createSessionWithModelPath:(NSString *)modelPath
                                              error:(NSError * _Nullable * _Nullable)error;

- (void)releaseSession:(nullable OrtSession *)session;

+ (NSError *)errorFromOrtStatus:(nullable OrtStatus *)status api:(const OrtApi *)api;

@end

NS_ASSUME_NONNULL_END
