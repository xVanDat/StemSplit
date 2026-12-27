#import "ORTContext.h"

static NSString *const kPrefUseCoreMLGPU = @"StemSplit.UseCoreMLGPU";

@interface ORTContext ()
@property (nonatomic, assign) const OrtApi *api;
@property (nonatomic, assign) OrtEnv *env;
@property (nonatomic, copy) NSString *lastBackendName;
@property (nonatomic, copy, nullable) NSString *lastFallbackReason;
@end

@implementation ORTContext

+ (instancetype)sharedContext {
    static ORTContext *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ORTContext alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _api = OrtGetApiBase()->GetApi(ORT_API_VERSION);
        _lastBackendName = @"CPU";
        _lastFallbackReason = nil;
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        if ([ud objectForKey:kPrefUseCoreMLGPU] == nil) {
            _useCoreMLGPU = YES;
        } else {
            _useCoreMLGPU = [ud boolForKey:kPrefUseCoreMLGPU];
        }
        if (_api) {
            OrtStatus *status = _api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "StemSplit", &_env);
            if (status) {
                _api->ReleaseStatus(status);
                _env = NULL;
            }
        }
    }
    return self;
}

- (void)setUseCoreMLGPU:(BOOL)useCoreMLGPU {
    _useCoreMLGPU = useCoreMLGPU;
    [[NSUserDefaults standardUserDefaults] setBool:useCoreMLGPU forKey:kPrefUseCoreMLGPU];
}

- (void)dealloc {
    if (_env && _api) {
        _api->ReleaseEnv(_env);
        _env = NULL;
    }
}

- (NSString *)coreMLCacheDirectoryWithSubdir:(NSString *)subdir {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = paths.firstObject ?: NSTemporaryDirectory();
    NSString *dir = [[base stringByAppendingPathComponent:@"StemSplitModels/CoreMLCache"] stringByAppendingPathComponent:subdir];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    return dir;
}

+ (NSError *)errorFromOrtStatus:(OrtStatus *)status api:(const OrtApi *)api {
    if (!status || !api) {
        return [NSError errorWithDomain:@"StemSplit.ORT"
                                   code:-1
                               userInfo:@{NSLocalizedDescriptionKey: @"Unknown ONNX Runtime error"}];
    }
    const char *msg = api->GetErrorMessage(status);
    NSString *desc = msg ? [NSString stringWithUTF8String:msg] : @"ONNX Runtime error";
    api->ReleaseStatus(status);
    return [NSError errorWithDomain:@"StemSplit.ORT"
                               code:-2
                           userInfo:@{NSLocalizedDescriptionKey: desc}];
}

/// coreMLMode: 0 = CPU only, 1 = MLProgram (CPUAndGPU), 2 = NeuralNetwork (CPUAndGPU), 3 = CoreML default (no options)
- (nullable OrtSession *)createSessionInternal:(NSString *)modelPath
                                    coreMLMode:(int)coreMLMode
                                         error:(NSError * _Nullable * _Nullable)error {
    OrtSessionOptions *opts = NULL;
    OrtStatus *status = _api->CreateSessionOptions(&opts);
    if (status) {
        if (error) *error = [ORTContext errorFromOrtStatus:status api:_api];
        else _api->ReleaseStatus(status);
        return NULL;
    }

    int cpuCount = (int)[[NSProcessInfo processInfo] activeProcessorCount];
    int intraThreads = MAX(1, MIN(cpuCount, 2));
    status = _api->SetIntraOpNumThreads(opts, intraThreads);
    if (status) _api->ReleaseStatus(status);

    status = _api->SetInterOpNumThreads(opts, 1);
    if (status) _api->ReleaseStatus(status);

    status = _api->SetSessionGraphOptimizationLevel(opts, ORT_ENABLE_ALL);
    if (status) _api->ReleaseStatus(status);

    status = _api->EnableCpuMemArena(opts);
    if (status) _api->ReleaseStatus(status);

    status = _api->EnableMemPattern(opts);
    if (status) _api->ReleaseStatus(status);

    NSString *backendLabel = @"CPU";
    if (coreMLMode > 0) {
        OrtStatus *epStatus = NULL;
        if (coreMLMode == 1) {
            NSString *cacheDir = [self coreMLCacheDirectoryWithSubdir:@"mlprogram"];
            const char *keys[]   = {"ModelFormat", "MLComputeUnits", "ModelCacheDirectory"};
            const char *values[] = {"MLProgram",   "CPUAndGPU",      [cacheDir fileSystemRepresentation]};
            epStatus = _api->SessionOptionsAppendExecutionProvider(opts, "CoreML", keys, values, 3);
            backendLabel = @"Metal GPU (MLProgram)";
        } else if (coreMLMode == 2) {
            NSString *cacheDir = [self coreMLCacheDirectoryWithSubdir:@"nn"];
            const char *keys[]   = {"ModelFormat",   "MLComputeUnits", "ModelCacheDirectory"};
            const char *values[] = {"NeuralNetwork", "CPUAndGPU",      [cacheDir fileSystemRepresentation]};
            epStatus = _api->SessionOptionsAppendExecutionProvider(opts, "CoreML", keys, values, 3);
            backendLabel = @"Metal GPU (NN)";
        } else {
            epStatus = _api->SessionOptionsAppendExecutionProvider(opts, "CoreML", NULL, NULL, 0);
            backendLabel = @"Metal GPU";
        }

        if (epStatus) {
            NSError *epErr = [ORTContext errorFromOrtStatus:epStatus api:_api];
            _api->ReleaseSessionOptions(opts);
            if (error) *error = epErr;
            return NULL;
        }
    }

    OrtSession *session = NULL;
    status = _api->CreateSession(_env, [modelPath fileSystemRepresentation], opts, &session);
    _api->ReleaseSessionOptions(opts);

    if (status) {
        if (error) *error = [ORTContext errorFromOrtStatus:status api:_api];
        else _api->ReleaseStatus(status);
        return NULL;
    }

    self.lastBackendName = backendLabel;
    return session;
}

- (nullable OrtSession *)createSessionWithModelPath:(NSString *)modelPath
                                              error:(NSError * _Nullable * _Nullable)error {
    if (!_api || !_env) {
        if (error) {
            *error = [NSError errorWithDomain:@"StemSplit.ORT"
                                         code:-10
                                     userInfo:@{NSLocalizedDescriptionKey: @"ONNX Runtime environment not initialized"}];
        }
        return NULL;
    }

    self.lastFallbackReason = nil;

    if (self.useCoreMLGPU) {
        NSMutableArray<NSString *> *reasons = [NSMutableArray array];
        const int modes[3] = {1, 2, 3};
        for (int i = 0; i < 3; ++i) {
            NSError *gpuErr = nil;
            OrtSession *gpuSession = [self createSessionInternal:modelPath coreMLMode:modes[i] error:&gpuErr];
            if (gpuSession) {
                self.lastFallbackReason = nil;
                return gpuSession;
            }
            if (gpuErr.localizedDescription.length > 0) {
                [reasons addObject:gpuErr.localizedDescription];
            }
        }
        self.lastFallbackReason = reasons.firstObject ?: @"CoreML EP unavailable";
    }

    return [self createSessionInternal:modelPath coreMLMode:0 error:error];
}

- (void)releaseSession:(OrtSession *)session {
    if (session && _api) {
        _api->ReleaseSession(session);
    }
}

@end
