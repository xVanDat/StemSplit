#import "StemMixerPlayer.h"
#import "AudioFileHelper.h"
#include <math.h>
#include <mach/mach_time.h>

@interface StemMixerPlayer ()
@property (nonatomic, strong) AVAudioEngine *engine;
@property (nonatomic, strong) AVAudioPlayerNode *vocalNode;
@property (nonatomic, strong) AVAudioPlayerNode *instNode;
@property (nonatomic, strong, nullable) AVAudioFile *vocalFile;
@property (nonatomic, strong, nullable) AVAudioFile *instFile;
@property (nonatomic, strong, nullable) NSURL *vocalURL;
@property (nonatomic, strong, nullable) NSURL *instURL;
@property (nonatomic, assign) AVAudioFramePosition totalFrames;
@property (nonatomic, assign) AVAudioFramePosition seekFrameOffset;
@property (nonatomic, assign) double sampleRate;
@property (nonatomic, assign) BOOL isLoaded;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) NSUInteger scheduleGeneration;
@end

@implementation StemMixerPlayer

- (instancetype)init {
    self = [super init];
    if (self) {
        _engine = [[AVAudioEngine alloc] init];
        _vocalNode = [[AVAudioPlayerNode alloc] init];
        _instNode  = [[AVAudioPlayerNode alloc] init];
        [_engine attachNode:_vocalNode];
        [_engine attachNode:_instNode];
        _vocalVolume = 1.0f;
        _instVolume  = 1.0f;
        _sampleRate  = 44100.0;
    }
    return self;
}

- (void)dealloc {
    [self stop];
    [_engine stop];
}

- (BOOL)loadVocalURL:(NSURL *)vocalURL
             instURL:(NSURL *)instURL
               error:(NSError * _Nullable * _Nullable)error {
    [self stop];
    if (self.engine.isRunning) {
        [self.engine stop];
    }

    AVAudioFile *vFile = [[AVAudioFile alloc] initForReading:vocalURL error:error];
    if (!vFile) return NO;
    AVAudioFile *iFile = [[AVAudioFile alloc] initForReading:instURL error:error];
    if (!iFile) return NO;

    self.vocalFile = vFile;
    self.instFile  = iFile;
    self.vocalURL  = vocalURL;
    self.instURL   = instURL;
    self.totalFrames = MIN(vFile.length, iFile.length);
    self.sampleRate  = vFile.processingFormat.sampleRate;
    self.seekFrameOffset = 0;

    AVAudioFormat *fmt = vFile.processingFormat;
    [self.engine disconnectNodeOutput:self.vocalNode];
    [self.engine disconnectNodeOutput:self.instNode];
    [self.engine connect:self.vocalNode to:self.engine.mainMixerNode format:fmt];
    [self.engine connect:self.instNode  to:self.engine.mainMixerNode format:fmt];

    self.vocalNode.volume = self.vocalVolume;
    self.instNode.volume  = self.instVolume;

    [self.engine prepare];
    if (![self.engine startAndReturnError:error]) {
        return NO;
    }

    self.isLoaded = YES;
    self.isPlaying = NO;
    return YES;
}

- (NSTimeInterval)duration {
    if (!self.isLoaded || self.sampleRate <= 0) return 0.0;
    return (NSTimeInterval)self.totalFrames / self.sampleRate;
}

- (NSTimeInterval)currentTime {
    if (!self.isLoaded || self.sampleRate <= 0) return 0.0;
    if (!self.isPlaying) {
        return (NSTimeInterval)self.seekFrameOffset / self.sampleRate;
    }
    AVAudioTime *nodeTime = self.vocalNode.lastRenderTime;
    if (!nodeTime || !nodeTime.isSampleTimeValid) {
        return (NSTimeInterval)self.seekFrameOffset / self.sampleRate;
    }
    AVAudioTime *playerTime = [self.vocalNode playerTimeForNodeTime:nodeTime];
    if (!playerTime) {
        return (NSTimeInterval)self.seekFrameOffset / self.sampleRate;
    }
    AVAudioFramePosition currentFrame = self.seekFrameOffset + playerTime.sampleTime;
    currentFrame = MAX(0, MIN(currentFrame, self.totalFrames));
    return (NSTimeInterval)currentFrame / self.sampleRate;
}

- (void)setVocalVolume:(float)vocalVolume {
    _vocalVolume = fmaxf(0.0f, fminf(1.0f, vocalVolume));
    self.vocalNode.volume = _vocalVolume;
}

- (void)setInstVolume:(float)instVolume {
    _instVolume = fmaxf(0.0f, fminf(1.0f, instVolume));
    self.instNode.volume = _instVolume;
}

- (void)scheduleAndStartFromFrame:(AVAudioFramePosition)startFrame {
    if (!self.isLoaded || !self.vocalFile || !self.instFile) return;

    self.scheduleGeneration += 1;
    NSUInteger gen = self.scheduleGeneration;

    [self.vocalNode stop];
    [self.instNode stop];

    AVAudioFramePosition clampedStart = MAX(0, MIN(startFrame, self.totalFrames));
    AVAudioFramePosition remaining = self.totalFrames - clampedStart;
    if (remaining <= 0) {
        clampedStart = 0;
        remaining = self.totalFrames;
    }
    self.seekFrameOffset = clampedStart;

    if (!self.engine.isRunning) {
        [self.engine startAndReturnError:nil];
    }

    __weak typeof(self) weakSelf = self;
    [self.vocalNode scheduleSegment:self.vocalFile
                      startingFrame:clampedStart
                         frameCount:(AVAudioFrameCount)remaining
                             atTime:nil
                  completionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.scheduleGeneration != gen) return;
            if (strongSelf.isPlaying) {
                strongSelf.isPlaying = NO;
                strongSelf.seekFrameOffset = 0;
                if (strongSelf.onPlaybackEnded) {
                    strongSelf.onPlaybackEnded();
                }
            }
        });
    }];

    [self.instNode scheduleSegment:self.instFile
                     startingFrame:clampedStart
                        frameCount:(AVAudioFrameCount)remaining
                            atTime:nil
                 completionHandler:nil];

    // Synchronized start time (+25ms host time) guarantees exact phase lock between both stems
    uint64_t nowHost = mach_absolute_time();
    uint64_t delayHost = [AVAudioTime hostTimeForSeconds:0.025];
    AVAudioTime *syncStart = [AVAudioTime timeWithHostTime:nowHost + delayHost];

    [self.vocalNode playAtTime:syncStart];
    [self.instNode  playAtTime:syncStart];
    self.isPlaying = YES;
}

- (void)play {
    if (!self.isLoaded || self.isPlaying) return;
    [self scheduleAndStartFromFrame:self.seekFrameOffset];
}

- (void)pause {
    if (!self.isLoaded || !self.isPlaying) return;
    NSTimeInterval cur = self.currentTime;
    self.seekFrameOffset = (AVAudioFramePosition)(cur * self.sampleRate);
    self.scheduleGeneration += 1;
    [self.vocalNode stop];
    [self.instNode stop];
    self.isPlaying = NO;
}

- (void)stop {
    self.scheduleGeneration += 1;
    [self.vocalNode stop];
    [self.instNode stop];
    self.seekFrameOffset = 0;
    self.isPlaying = NO;
}

- (void)seekToTime:(NSTimeInterval)time {
    if (!self.isLoaded) return;
    NSTimeInterval clamped = MAX(0.0, MIN(time, self.duration));
    AVAudioFramePosition frame = (AVAudioFramePosition)(clamped * self.sampleRate);
    BOOL wasPlaying = self.isPlaying;
    self.seekFrameOffset = frame;
    if (wasPlaying) {
        [self scheduleAndStartFromFrame:frame];
    }
}

- (void)exportMixToURL:(NSURL *)outputURL
                format:(StemExportFormat)format
             vocalGain:(float)vocalGain
              instGain:(float)instGain
              progress:(nullable void (^)(float progress))progressBlock
            completion:(void (^)(BOOL success, NSError * _Nullable error))completion {
    NSURL *vURL = self.vocalURL;
    NSURL *iURL = self.instURL;
    if (!vURL || !iURL) {
        completion(NO, [NSError errorWithDomain:@"StemSplit.Export"
                                           code:-1
                                       userInfo:@{NSLocalizedDescriptionKey: @"No separated stems loaded"}]);
        return;
    }

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *err = nil;
        AVAudioFile *vFile = [[AVAudioFile alloc] initForReading:vURL error:&err];
        AVAudioFile *iFile = vFile ? [[AVAudioFile alloc] initForReading:iURL error:&err] : nil;
        if (!vFile || !iFile) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err); });
            return;
        }

        [[NSFileManager defaultManager] removeItemAtURL:outputURL error:nil];

        AVAudioFormat *procFmt = [AudioFileHelper standardProcessingFormat];
        NSDictionary *settings = nil;
        if (format == StemExportFormatM4A) {
            settings = @{
                AVFormatIDKey: @(kAudioFormatMPEG4AAC),
                AVSampleRateKey: @(44100.0),
                AVNumberOfChannelsKey: @(2),
                AVEncoderBitRateKey: @(256000)
            };
        } else {
            settings = @{
                AVFormatIDKey: @(kAudioFormatLinearPCM),
                AVSampleRateKey: @(44100.0),
                AVNumberOfChannelsKey: @(2),
                AVLinearPCMBitDepthKey: @(16),
                AVLinearPCMIsFloatKey: @NO,
                AVLinearPCMIsBigEndianKey: @NO,
                AVLinearPCMIsNonInterleaved: @NO
            };
        }

        AVAudioFile *outFile = [[AVAudioFile alloc] initForWriting:outputURL
                                                          settings:settings
                                                      commonFormat:procFmt.commonFormat
                                                       interleaved:NO
                                                             error:&err];
        if (!outFile) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err); });
            return;
        }

        AVAudioFramePosition total = MIN(vFile.length, iFile.length);
        AVAudioFramePosition pos = 0;
        const AVAudioFrameCount chunkSize = 44100;

        AVAudioPCMBuffer *vBuf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:procFmt frameCapacity:chunkSize];
        AVAudioPCMBuffer *iBuf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:procFmt frameCapacity:chunkSize];
        AVAudioPCMBuffer *oBuf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:procFmt frameCapacity:chunkSize];

        while (pos < total) {
            @autoreleasepool {
                AVAudioFrameCount toRead = (AVAudioFrameCount)MIN((AVAudioFramePosition)chunkSize, total - pos);
                if (![vFile readIntoBuffer:vBuf frameCount:toRead error:&err] ||
                    ![iFile readIntoBuffer:iBuf frameCount:toRead error:&err]) {
                    dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err); });
                    return;
                }
                AVAudioFrameCount count = MIN(vBuf.frameLength, iBuf.frameLength);
                if (count == 0) break;

                oBuf.frameLength = count;
                for (int ch = 0; ch < 2; ++ch) {
                    const float *vp = vBuf.floatChannelData[ch];
                    const float *ip = iBuf.floatChannelData[ch];
                    float *op = oBuf.floatChannelData[ch];
                    for (AVAudioFrameCount k = 0; k < count; ++k) {
                        float sample = vp[k] * vocalGain + ip[k] * instGain;
                        // Soft clamp to [-1, 1]
                        if (sample > 1.0f) sample = 1.0f;
                        else if (sample < -1.0f) sample = -1.0f;
                        op[k] = sample;
                    }
                }

                if (![outFile writeFromBuffer:oBuf error:&err]) {
                    dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err); });
                    return;
                }

                pos += count;
                if (progressBlock) {
                    float p = (total > 0) ? ((float)pos / (float)total) : 1.0f;
                    dispatch_async(dispatch_get_main_queue(), ^{ progressBlock(p); });
                }
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{ completion(YES, nil); });
    });
}

@end
