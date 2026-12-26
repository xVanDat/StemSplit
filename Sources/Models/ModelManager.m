#import "ModelManager.h"

static NSString *const kSpleeterVocalsURL = @"https://huggingface.co/csukuangfj/sherpa-onnx-spleeter-2stems/resolve/main/vocals.onnx";
static NSString *const kSpleeterAccURL    = @"https://huggingface.co/csukuangfj/sherpa-onnx-spleeter-2stems/resolve/main/accompaniment.onnx";
static NSString *const kMDXNetInstHQ3URL  = @"https://github.com/k2-fsa/sherpa-onnx/releases/download/source-separation-models/UVR-MDX-NET-Inst_HQ_3.onnx";

@interface ModelDownloadJob : NSObject
@property (nonatomic, assign) StemEngineType engineType;
@property (nonatomic, strong) NSArray<NSURL *> *urls;
@property (nonatomic, strong) NSArray<NSString *> *destPaths;
@property (nonatomic, assign) NSUInteger currentIndex;
@property (nonatomic, strong, nullable) NSURLSessionDownloadTask *activeTask;
@property (nonatomic, copy, nullable) ModelDownloadProgressBlock progressBlock;
@property (nonatomic, copy, nullable) ModelDownloadCompletionBlock completionBlock;
@end

@implementation ModelDownloadJob
@end

@interface ModelManager () <NSURLSessionDownloadDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, ModelDownloadJob *> *jobs;
@end

@implementation ModelManager

+ (instancetype)sharedManager {
    static ModelManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ModelManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _jobs = [NSMutableDictionary dictionary];
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.timeoutIntervalForRequest = 60.0;
        cfg.timeoutIntervalForResource = 3600.0;
        _session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:[NSOperationQueue mainQueue]];
        [[NSFileManager defaultManager] createDirectoryAtPath:[self modelsDirectory]
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
    }
    return self;
}

- (NSString *)modelsDirectory {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = paths.firstObject ?: NSTemporaryDirectory();
    return [base stringByAppendingPathComponent:@"StemSplitModels"];
}

- (NSString *)spleeterVocalsPath {
    return [[self modelsDirectory] stringByAppendingPathComponent:@"spleeter_vocals.onnx"];
}

- (NSString *)spleeterAccompanimentPath {
    return [[self modelsDirectory] stringByAppendingPathComponent:@"spleeter_accompaniment.onnx"];
}

- (NSString *)mdxNetModelPath {
    return [[self modelsDirectory] stringByAppendingPathComponent:@"UVR-MDX-NET-Inst_HQ_3.onnx"];
}

- (BOOL)fileExistsNonEmpty:(NSString *)path {
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
    return attrs && [attrs fileSize] > 1024 * 1024; // > 1MB sanity check
}

- (BOOL)isSpleeterInstalled {
    return [self fileExistsNonEmpty:[self spleeterVocalsPath]] &&
           [self fileExistsNonEmpty:[self spleeterAccompanimentPath]];
}

- (BOOL)isMDXNetInstalled {
    return [self fileExistsNonEmpty:[self mdxNetModelPath]];
}

- (BOOL)isEngineInstalled:(StemEngineType)engineType {
    return (engineType == StemEngineTypeSpleeter) ? [self isSpleeterInstalled] : [self isMDXNetInstalled];
}

- (NSString *)installedSizeStringForEngine:(StemEngineType)engineType {
    NSFileManager *fm = [NSFileManager defaultManager];
    unsigned long long total = 0;
    if (engineType == StemEngineTypeSpleeter) {
        total += [[fm attributesOfItemAtPath:[self spleeterVocalsPath] error:nil] fileSize];
        total += [[fm attributesOfItemAtPath:[self spleeterAccompanimentPath] error:nil] fileSize];
    } else {
        total += [[fm attributesOfItemAtPath:[self mdxNetModelPath] error:nil] fileSize];
    }
    if (total == 0) return @"Not downloaded";
    return [NSString stringWithFormat:@"%.1f MB", (double)total / (1024.0 * 1024.0)];
}

- (void)downloadEngine:(StemEngineType)engineType
              progress:(nullable ModelDownloadProgressBlock)progress
            completion:(nullable ModelDownloadCompletionBlock)completion {
    NSNumber *key = @(engineType);
    if (self.jobs[key]) {
        [self cancelDownloadForEngine:engineType];
    }

    ModelDownloadJob *job = [[ModelDownloadJob alloc] init];
    job.engineType = engineType;
    job.progressBlock = progress;
    job.completionBlock = completion;
    job.currentIndex = 0;

    if (engineType == StemEngineTypeSpleeter) {
        job.urls = @[[NSURL URLWithString:kSpleeterVocalsURL], [NSURL URLWithString:kSpleeterAccURL]];
        job.destPaths = @[[self spleeterVocalsPath], [self spleeterAccompanimentPath]];
    } else {
        job.urls = @[[NSURL URLWithString:kMDXNetInstHQ3URL]];
        job.destPaths = @[[self mdxNetModelPath]];
    }

    self.jobs[key] = job;
    [self startNextTaskForJob:job];
}

- (void)startNextTaskForJob:(ModelDownloadJob *)job {
    if (job.currentIndex >= job.urls.count) {
        [self.jobs removeObjectForKey:@(job.engineType)];
        if (job.completionBlock) job.completionBlock(YES, nil);
        return;
    }

    NSURL *url = job.urls[job.currentIndex];
    NSURLSessionDownloadTask *task = [self.session downloadTaskWithURL:url];
    task.taskDescription = [NSString stringWithFormat:@"%ld", (long)job.engineType];
    job.activeTask = task;

    if (job.progressBlock) {
        float baseProgress = (float)job.currentIndex / (float)job.urls.count;
        NSString *label = [NSString stringWithFormat:@"Downloading %lu/%lu...",
                           (unsigned long)(job.currentIndex + 1), (unsigned long)job.urls.count];
        job.progressBlock(baseProgress, label);
    }
    [task resume];
}

- (void)cancelDownloadForEngine:(StemEngineType)engineType {
    NSNumber *key = @(engineType);
    ModelDownloadJob *job = self.jobs[key];
    if (job) {
        [job.activeTask cancel];
        [self.jobs removeObjectForKey:key];
    }
}

- (BOOL)deleteEngineModels:(StemEngineType)engineType error:(NSError * _Nullable * _Nullable)error {
    [self cancelDownloadForEngine:engineType];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (engineType == StemEngineTypeSpleeter) {
        [fm removeItemAtPath:[self spleeterVocalsPath] error:nil];
        [fm removeItemAtPath:[self spleeterAccompanimentPath] error:nil];
    } else {
        [fm removeItemAtPath:[self mdxNetModelPath] error:nil];
    }
    return YES;
}

- (BOOL)importCustomMDXModelFromURL:(NSURL *)sourceURL error:(NSError * _Nullable * _Nullable)error {
    BOOL accessed = [sourceURL startAccessingSecurityScopedResource];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dest = [self mdxNetModelPath];
    [fm removeItemAtPath:dest error:nil];
    BOOL ok = [fm copyItemAtURL:sourceURL toURL:[NSURL fileURLWithPath:dest] error:error];
    if (accessed) [sourceURL stopAccessingSecurityScopedResource];
    return ok;
}

#pragma mark - NSURLSessionDownloadDelegate

- (nullable ModelDownloadJob *)jobForTask:(NSURLSessionTask *)task {
    if (!task.taskDescription) return nil;
    return self.jobs[@(task.taskDescription.integerValue)];
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
      didWriteData:(int64_t)bytesWritten
 totalBytesWritten:(int64_t)totalBytesWritten
totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    ModelDownloadJob *job = [self jobForTask:downloadTask];
    if (!job || !job.progressBlock) return;

    float fileProgress = (totalBytesExpectedToWrite > 0)
        ? ((float)totalBytesWritten / (float)totalBytesExpectedToWrite)
        : 0.0f;
    float overall = ((float)job.currentIndex + fileProgress) / (float)job.urls.count;
    NSString *status = [NSString stringWithFormat:@"File %lu/%lu — %.1f / %.1f MB",
                        (unsigned long)(job.currentIndex + 1),
                        (unsigned long)job.urls.count,
                        (double)totalBytesWritten / (1024.0 * 1024.0),
                        (double)MAX(totalBytesExpectedToWrite, 0) / (1024.0 * 1024.0)];
    job.progressBlock(overall, status);
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
didFinishDownloadingToURL:(NSURL *)location {
    ModelDownloadJob *job = [self jobForTask:downloadTask];
    if (!job) return;

    NSHTTPURLResponse *resp = (NSHTTPURLResponse *)downloadTask.response;
    if ([resp isKindOfClass:[NSHTTPURLResponse class]] && resp.statusCode >= 400) {
        NSError *httpErr = [NSError errorWithDomain:@"StemSplit.Download"
                                               code:resp.statusCode
                                           userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"HTTP %ld while downloading model", (long)resp.statusCode]}];
        [self.jobs removeObjectForKey:@(job.engineType)];
        if (job.completionBlock) job.completionBlock(NO, httpErr);
        return;
    }

    NSString *destPath = job.destPaths[job.currentIndex];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:destPath error:nil];
    NSError *moveErr = nil;
    if (![fm moveItemAtURL:location toURL:[NSURL fileURLWithPath:destPath] error:&moveErr]) {
        [self.jobs removeObjectForKey:@(job.engineType)];
        if (job.completionBlock) job.completionBlock(NO, moveErr);
        return;
    }

    job.currentIndex += 1;
    [self startNextTaskForJob:job];
}

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
didCompleteWithError:(NSError *)error {
    if (!error) return;
    ModelDownloadJob *job = [self jobForTask:task];
    if (!job) return;
    [self.jobs removeObjectForKey:@(job.engineType)];
    if (job.completionBlock) job.completionBlock(NO, error);
}

@end
