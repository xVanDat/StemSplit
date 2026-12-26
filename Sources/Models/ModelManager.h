#import <Foundation/Foundation.h>
#import "../Engines/StemSeparatorEngine.h"

NS_ASSUME_NONNULL_BEGIN

typedef void (^ModelDownloadProgressBlock)(float progress, NSString *statusText);
typedef void (^ModelDownloadCompletionBlock)(BOOL success, NSError * _Nullable error);

@interface ModelManager : NSObject

+ (instancetype)sharedManager;

- (NSString *)modelsDirectory;

// Spleeter 2-Stems
- (NSString *)spleeterVocalsPath;
- (NSString *)spleeterAccompanimentPath;
- (BOOL)isSpleeterInstalled;

// UVR-MDX-NET
- (NSString *)mdxNetModelPath;
- (BOOL)isMDXNetInstalled;

- (BOOL)isEngineInstalled:(StemEngineType)engineType;
- (NSString *)installedSizeStringForEngine:(StemEngineType)engineType;

- (void)downloadEngine:(StemEngineType)engineType
              progress:(nullable ModelDownloadProgressBlock)progress
            completion:(nullable ModelDownloadCompletionBlock)completion;

- (void)cancelDownloadForEngine:(StemEngineType)engineType;
- (BOOL)deleteEngineModels:(StemEngineType)engineType error:(NSError * _Nullable * _Nullable)error;

/// Import a user-provided .onnx file for UVR-MDX-NET from Files app.
- (BOOL)importCustomMDXModelFromURL:(NSURL *)sourceURL error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
