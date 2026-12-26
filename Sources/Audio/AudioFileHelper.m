#import "AudioFileHelper.h"
#include <string.h>

@implementation AudioFileHelper

+ (AVAudioFormat *)standardProcessingFormat {
    return [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100.0 channels:2];
}

+ (AVAudioFramePosition)convertToStandardWAV:(NSURL *)inputURL
                                   outputURL:(NSURL *)outputWAVURL
                                       error:(NSError * _Nullable * _Nullable)error {
    AVAudioFile *inFile = [[AVAudioFile alloc] initForReading:inputURL error:error];
    if (!inFile) return 0;

    AVAudioFormat *inFmt = inFile.processingFormat;
    AVAudioFormat *outFmt = [self standardProcessingFormat];

    [[NSFileManager defaultManager] removeItemAtURL:outputWAVURL error:nil];
    AVAudioFile *outFile = [self createOutputWAVAtURL:outputWAVURL error:error];
    if (!outFile) return 0;

    AVAudioConverter *converter = [[AVAudioConverter alloc] initFromFormat:inFmt toFormat:outFmt];
    if (!converter) {
        if (error) {
            *error = [NSError errorWithDomain:@"StemSplit.Audio"
                                         code:-1
                                     userInfo:@{NSLocalizedDescriptionKey: @"Failed to create AVAudioConverter"}];
        }
        return 0;
    }

    const AVAudioFrameCount chunkFrames = 44100; // ~1 second per read
    AVAudioPCMBuffer *inBuffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:inFmt frameCapacity:chunkFrames];
    AVAudioPCMBuffer *outBuffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:outFmt frameCapacity:chunkFrames];

    __block BOOL reachedEOF = NO;
    __block NSError *readErr = nil;
    AVAudioFramePosition totalWritten = 0;

    while (!reachedEOF) {
        @autoreleasepool {
            outBuffer.frameLength = 0;
            NSError *convErr = nil;
            AVAudioConverterOutputStatus status = [converter convertToBuffer:outBuffer
                                                                       error:&convErr
                                                          withInputFromBlock:^AVAudioBuffer * _Nullable(AVAudioPacketCount inNumberOfPackets, AVAudioConverterInputStatus *outStatus) {
                if (reachedEOF) {
                    *outStatus = AVAudioConverterInputStatus_EndOfStream;
                    return nil;
                }
                NSError *rErr = nil;
                AVAudioFrameCount toRead = MIN(chunkFrames, inNumberOfPackets);
                if (toRead == 0) toRead = chunkFrames;
                BOOL ok = [inFile readIntoBuffer:inBuffer frameCount:toRead error:&rErr];
                if (!ok || inBuffer.frameLength == 0) {
                    reachedEOF = YES;
                    if (rErr && inFile.framePosition < inFile.length) {
                        readErr = rErr;
                    }
                    *outStatus = AVAudioConverterInputStatus_EndOfStream;
                    return nil;
                }
                *outStatus = AVAudioConverterInputStatus_HaveData;
                return inBuffer;
            }];

            if (status == AVAudioConverterOutputStatus_Error) {
                if (error) *error = convErr ?: readErr;
                return 0;
            }
            if (outBuffer.frameLength > 0) {
                if (![outFile writeFromBuffer:outBuffer error:error]) {
                    return 0;
                }
                totalWritten += outBuffer.frameLength;
            }
            if (status == AVAudioConverterOutputStatus_EndOfStream) {
                break;
            }
        }
    }

    return totalWritten;
}

+ (nullable AVAudioFile *)createOutputWAVAtURL:(NSURL *)url
                                         error:(NSError * _Nullable * _Nullable)error {
    [[NSFileManager defaultManager] removeItemAtURL:url error:nil];
    AVAudioFormat *fmt = [self standardProcessingFormat];
    NSDictionary *settings = @{
        AVFormatIDKey: @(kAudioFormatLinearPCM),
        AVSampleRateKey: @(44100.0),
        AVNumberOfChannelsKey: @(2),
        AVLinearPCMBitDepthKey: @(32),
        AVLinearPCMIsFloatKey: @YES,
        AVLinearPCMIsBigEndianKey: @NO,
        AVLinearPCMIsNonInterleaved: @NO
    };
    return [[AVAudioFile alloc] initForWriting:url
                                      settings:settings
                                  commonFormat:fmt.commonFormat
                                   interleaved:NO
                                         error:error];
}

+ (BOOL)readStereoFramesFromFile:(AVAudioFile *)file
                      startFrame:(AVAudioFramePosition)startFrame
                      frameCount:(AVAudioFrameCount)frameCount
                       leftBuffer:(float *)leftOut
                      rightBuffer:(float *)rightOut
                           error:(NSError * _Nullable * _Nullable)error {
    memset(leftOut, 0, frameCount * sizeof(float));
    memset(rightOut, 0, frameCount * sizeof(float));

    if (startFrame >= file.length || frameCount == 0) {
        return YES;
    }

    AVAudioFramePosition readStart = MAX(0, startFrame);
    AVAudioFrameCount outOffset = (startFrame < 0) ? (AVAudioFrameCount)(-startFrame) : 0;
    if (outOffset >= frameCount) return YES;

    AVAudioFrameCount remaining = frameCount - outOffset;
    AVAudioFramePosition avail = file.length - readStart;
    AVAudioFrameCount toRead = (AVAudioFrameCount)MIN((AVAudioFramePosition)remaining, avail);
    if (toRead == 0) return YES;

    file.framePosition = readStart;
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:file.processingFormat frameCapacity:toRead];
    if (![file readIntoBuffer:buf frameCount:toRead error:error]) {
        return NO;
    }

    AVAudioFrameCount got = buf.frameLength;
    float *const *ch = buf.floatChannelData;
    if (ch && got > 0) {
        memcpy(leftOut + outOffset, ch[0], got * sizeof(float));
        if (buf.format.channelCount >= 2) {
            memcpy(rightOut + outOffset, ch[1], got * sizeof(float));
        } else {
            memcpy(rightOut + outOffset, ch[0], got * sizeof(float));
        }
    }
    return YES;
}

+ (BOOL)writeStereoFramesToFile:(AVAudioFile *)file
                     leftBuffer:(const float *)leftIn
                    rightBuffer:(const float *)rightIn
                     frameCount:(AVAudioFrameCount)frameCount
                          error:(NSError * _Nullable * _Nullable)error {
    if (frameCount == 0) return YES;
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:[self standardProcessingFormat]
                                                          frameCapacity:frameCount];
    buf.frameLength = frameCount;
    memcpy(buf.floatChannelData[0], leftIn, frameCount * sizeof(float));
    memcpy(buf.floatChannelData[1], rightIn, frameCount * sizeof(float));
    return [file writeFromBuffer:buf error:error];
}

@end
