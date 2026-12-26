#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, StemExportFormat) {
    StemExportFormatM4A = 0,
    StemExportFormatWAV = 1
};

@interface StemMixerPlayer : NSObject

@property (nonatomic, readonly) BOOL isLoaded;
@property (nonatomic, readonly) BOOL isPlaying;
@property (nonatomic, readonly) NSTimeInterval duration;
@property (nonatomic, readonly) NSTimeInterval currentTime;

/// Real-time gain 0.0 to 1.0 (0% to 100%)
@property (nonatomic, assign) float vocalVolume;
@property (nonatomic, assign) float instVolume;

@property (nonatomic, copy, nullable) void (^onPlaybackEnded)(void);

- (BOOL)loadVocalURL:(NSURL *)vocalURL
             instURL:(NSURL *)instURL
               error:(NSError * _Nullable * _Nullable)error;

- (void)play;
- (void)pause;
- (void)stop;
- (void)seekToTime:(NSTimeInterval)time;

/// Streams vocal.wav and inst.wav through a gain mix and writes to .m4a (AAC) or .wav.
- (void)exportMixToURL:(NSURL *)outputURL
                format:(StemExportFormat)format
             vocalGain:(float)vocalGain
              instGain:(float)instGain
              progress:(nullable void (^)(float progress))progressBlock
            completion:(void (^)(BOOL success, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
