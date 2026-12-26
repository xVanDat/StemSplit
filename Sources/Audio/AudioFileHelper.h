#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Streaming audio conversion & WAV file I/O helper (44.1 kHz Stereo Float32).
/// Keeps memory usage minimal on 3GB RAM devices (iPhone 7 Plus).
@interface AudioFileHelper : NSObject

+ (AVAudioFormat *)standardProcessingFormat;

/// Decodes and resamples any audio file (MP3, M4A, WAV, FLAC...) to a temporary 44.1kHz Stereo Float32 WAV file.
/// Returns total frame count (> 0) on success, or 0 on failure.
+ (AVAudioFramePosition)convertToStandardWAV:(NSURL *)inputURL
                                   outputURL:(NSURL *)outputWAVURL
                                       error:(NSError * _Nullable * _Nullable)error;

/// Creates an empty 44.1kHz Stereo Float32 WAV file ready for sequential chunk writes.
+ (nullable AVAudioFile *)createOutputWAVAtURL:(NSURL *)url
                                         error:(NSError * _Nullable * _Nullable)error;

/// Reads [frameCount] frames starting at [startFrame] into caller-provided float buffers (zero-padded past EOF).
+ (BOOL)readStereoFramesFromFile:(AVAudioFile *)file
                      startFrame:(AVAudioFramePosition)startFrame
                      frameCount:(AVAudioFrameCount)frameCount
                       leftBuffer:(float *)leftOut
                      rightBuffer:(float *)rightOut
                           error:(NSError * _Nullable * _Nullable)error;

/// Appends stereo float frames to an open output AVAudioFile.
+ (BOOL)writeStereoFramesToFile:(AVAudioFile *)file
                     leftBuffer:(const float *)leftIn
                    rightBuffer:(const float *)rightIn
                     frameCount:(AVAudioFrameCount)frameCount
                          error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
