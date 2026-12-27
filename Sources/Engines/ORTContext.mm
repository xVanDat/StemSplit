#import "ORTContext.h"

static NSString *const kPrefUseCoreMLGPU = @"StemSplit.UseCoreMLGPU";

@interface ORTContext ()
@property (nonatomic, assign) const OrtApi *api;
@property (nonatomic, assign) OrtEnv *env;
@property (nonatomic, copy) NSString *lastBackendName;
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

- (NSString *)coreMLCacheDirectory {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = paths.firstObject ?: NSTemporaryDirectory();
    NSString *dir = [base stringByAppendingPathComponent:@"StemSplitModels/CoreMLCache"];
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

- (nullable OrtSession *)createSessionInternal:(NSString *)modelPath
                                  enableCoreML:(BOOL)enableCoreML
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

    // Enable CPU memory arena & memory pattern for 2-3x faster CPU ops
    // (Sessions are released immediately after each song to keep RAM clean on 3GB devices)
    status = _api->EnableCpuMemArena(opts);
    if (status) _api->ReleaseStatus(status);

    status = _api->EnableMemPattern(opts);
    if (status) _api->ReleaseStatus(status);

    BOOL coreMLAttached = NO;
    if (enableCoreML) {
        NSString *cacheDir = [self coreMLCacheDirectory];
        const char *keys[] = {
            "ModelFormat",
            "MLComputeUnits",
            "EnableOnSubgraphs",
            "ModelCacheDirectory"
        };
        const char *values[] = {
            "NeuralNetwork",
            "CPUAndGPU",
            "1",
            [cacheDir fileSystemRepresentation]
        };
        OrtStatus *epStatus = _api->SessionOptionsAppendExecutionProvider(opts, "CoreML", keys, values, 4);
        if (epStatus) {
            _api->ReleaseStatus(epStatus);
        } else {
            coreMLAttached = YES;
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

    self.lastBackendName = coreMLAttached ? @"Metal GPU" : @"CPU";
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

    if (self.useCoreMLGPU) {
        NSError *gpuErr = nil;
        OrtSession *gpuSession = [self createSessionInternal:modelPath enableCoreML:YES error:&gpuErr];
        if (gpuSession) {
            return gpuSession;
        }
        // Fallback seamlessly to optimized CPU if CoreML EP rejects any model operator on iOS 15
    }

    return [self createSessionInternal:modelPath enableCoreML:NO error:error];
}

- (void)releaseSession:(OrtSession *)session {
    if (session && _api) {
        _api->ReleaseSession(session);
    }
}

@end
