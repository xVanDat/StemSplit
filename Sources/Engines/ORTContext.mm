#import "ORTContext.h"

@interface ORTContext ()
@property (nonatomic, assign) const OrtApi *api;
@property (nonatomic, assign) OrtEnv *env;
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

- (void)dealloc {
    if (_env && _api) {
        _api->ReleaseEnv(_env);
        _env = NULL;
    }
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

    OrtSessionOptions *opts = NULL;
    OrtStatus *status = _api->CreateSessionOptions(&opts);
    if (status) {
        if (error) *error = [ORTContext errorFromOrtStatus:status api:_api];
        else _api->ReleaseStatus(status);
        return NULL;
    }

    // Optimize thread count & memory footprint for Apple A10 Fusion (2 high-perf cores, 3GB RAM)
    int cpuCount = (int)[[NSProcessInfo processInfo] activeProcessorCount];
    int intraThreads = MAX(1, MIN(cpuCount, 2));
    status = _api->SetIntraOpNumThreads(opts, intraThreads);
    if (status) _api->ReleaseStatus(status);

    status = _api->SetInterOpNumThreads(opts, 1);
    if (status) _api->ReleaseStatus(status);

    status = _api->SetSessionGraphOptimizationLevel(opts, ORT_ENABLE_ALL);
    if (status) _api->ReleaseStatus(status);

    // Disable arena growth spikes to keep Jetsam memory usage predictable on 3GB devices
    status = _api->DisableCpuMemArena(opts);
    if (status) _api->ReleaseStatus(status);

    status = _api->EnableMemPattern(opts);
    if (status) _api->ReleaseStatus(status);

    OrtSession *session = NULL;
    status = _api->CreateSession(_env, [modelPath fileSystemRepresentation], opts, &session);
    _api->ReleaseSessionOptions(opts);

    if (status) {
        if (error) *error = [ORTContext errorFromOrtStatus:status api:_api];
        else _api->ReleaseStatus(status);
        return NULL;
    }

    return session;
}

- (void)releaseSession:(OrtSession *)session {
    if (session && _api) {
        _api->ReleaseSession(session);
    }
}

@end
