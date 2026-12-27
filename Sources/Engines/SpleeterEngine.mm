#import "SpleeterEngine.h"
#import "ORTContext.h"
#import "../DSP/STFTProcessor.h"
#import "../Audio/AudioFileHelper.h"
#include <vector>
#include <cmath>
#include <algorithm>

static const int kSpleeterNFFT   = 4096;
static const int kSpleeterHop    = 1024;
static const int kSpleeterBins   = 1024; // 0..1023 (~11 kHz)
static const int kSpleeterFrames = 512;  // ~11.88 seconds per inference split

@interface SpleeterEngine ()
@property (nonatomic, copy) NSString *vocalsModelPath;
@property (nonatomic, copy) NSString *accompanimentModelPath;
@end

@implementation SpleeterEngine

- (instancetype)initWithVocalsModelPath:(NSString *)vocalsPath
                  accompanimentModelPath:(NSString *)accompanimentPath {
    self = [super init];
    if (self) {
        _vocalsModelPath = [vocalsPath copy];
        _accompanimentModelPath = [accompanimentPath copy];
    }
    return self;
}

- (StemEngineType)engineType {
    return StemEngineTypeSpleeter;
}

- (NSString *)displayName {
    return @"Spleeter 2-Stems (Fast)";
}

static bool runSpleeterSession(const OrtApi *api,
                               OrtSession *session,
                               OrtMemoryInfo *memInfo,
                               OrtAllocator *allocator,
                               std::vector<float> &inputTensorData,
                               std::vector<float> &outputTensorData,
                               NSError **error) {
    char *inName = NULL;
    char *outName = NULL;
    OrtStatus *st = api->SessionGetInputName(session, 0, allocator, &inName);
    if (st) {
        if (error) *error = [ORTContext errorFromOrtStatus:st api:api];
        else api->ReleaseStatus(st);
        return false;
    }
    st = api->SessionGetOutputName(session, 0, allocator, &outName);
    if (st) {
        allocator->Free(allocator, inName);
        if (error) *error = [ORTContext errorFromOrtStatus:st api:api];
        else api->ReleaseStatus(st);
        return false;
    }

    int64_t shape[4] = {2, 1, kSpleeterFrames, kSpleeterBins};
    OrtValue *inTensor = NULL;
    st = api->CreateTensorWithDataAsOrtValue(memInfo,
                                             inputTensorData.data(),
                                             inputTensorData.size() * sizeof(float),
                                             shape, 4,
                                             ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
                                             &inTensor);
    if (st) {
        allocator->Free(allocator, inName);
        allocator->Free(allocator, outName);
        if (error) *error = [ORTContext errorFromOrtStatus:st api:api];
        else api->ReleaseStatus(st);
        return false;
    }

    const char *inNames[] = {inName};
    const char *outNames[] = {outName};
    OrtValue *outTensor = NULL;
    st = api->Run(session, NULL, inNames, (const OrtValue *const *)&inTensor, 1, outNames, 1, &outTensor);

    api->ReleaseValue(inTensor);
    allocator->Free(allocator, inName);
    allocator->Free(allocator, outName);

    if (st) {
        if (error) *error = [ORTContext errorFromOrtStatus:st api:api];
        else api->ReleaseStatus(st);
        return false;
    }

    float *outPtr = NULL;
    st = api->GetTensorMutableData(outTensor, (void **)&outPtr);
    if (st || !outPtr) {
        api->ReleaseValue(outTensor);
        if (error) *error = [ORTContext errorFromOrtStatus:st api:api];
        else if (st) api->ReleaseStatus(st);
        return false;
    }

    size_t elemCount = (size_t)2 * 1 * kSpleeterFrames * kSpleeterBins;
    outputTensorData.assign(outPtr, outPtr + elemCount);
    api->ReleaseValue(outTensor);
    return true;
}

- (BOOL)separateAudioAtURL:(NSURL *)inputURL
            outputVocalURL:(NSURL *)vocalURL
             outputInstURL:(NSURL *)instURL
                  progress:(nullable StemProgressBlock)progressBlock
                cancelFlag:(volatile BOOL *)cancelFlag
                     error:(NSError * _Nullable * _Nullable)error {
    if (progressBlock) progressBlock(0.02f, @"Decoding audio (44.1 kHz)...");

    NSURL *tempInURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"stemsplit_spleeter_in.wav"]];
    AVAudioFramePosition totalFrames = [AudioFileHelper convertToStandardWAV:inputURL outputURL:tempInURL error:error];
    if (totalFrames <= 0) return NO;

    AVAudioFile *inFile = [[AVAudioFile alloc] initForReading:tempInURL error:error];
    if (!inFile) {
        [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];
        return NO;
    }

    if (progressBlock) progressBlock(0.06f, @"Loading Spleeter ONNX models...");

    ORTContext *ort = [ORTContext sharedContext];
    const OrtApi *api = ort.api;

    OrtSession *vocalSession = [ort createSessionWithModelPath:self.vocalsModelPath error:error];
    if (!vocalSession) {
        [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];
        return NO;
    }

    OrtSession *accSession = [ort createSessionWithModelPath:self.accompanimentModelPath error:error];
    if (!accSession) {
        [ort releaseSession:vocalSession];
        [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];
        return NO;
    }

    OrtMemoryInfo *memInfo = NULL;
    OrtAllocator *allocator = NULL;
    OrtStatus *memSt = api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memInfo);
    if (memSt) {
        if (error) *error = [ORTContext errorFromOrtStatus:memSt api:api];
        else api->ReleaseStatus(memSt);
        [ort releaseSession:vocalSession];
        [ort releaseSession:accSession];
        [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];
        return NO;
    }
    OrtStatus *allocSt = api->GetAllocatorWithDefaultOptions(&allocator);
    if (allocSt) {
        if (error) *error = [ORTContext errorFromOrtStatus:allocSt api:api];
        else api->ReleaseStatus(allocSt);
        api->ReleaseMemoryInfo(memInfo);
        [ort releaseSession:vocalSession];
        [ort releaseSession:accSession];
        [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];
        return NO;
    }

    AVAudioFile *vocalFile = [AudioFileHelper createOutputWAVAtURL:vocalURL error:error];
    AVAudioFile *instFile  = [AudioFileHelper createOutputWAVAtURL:instURL error:error];
    if (!vocalFile || !instFile) {
        api->ReleaseMemoryInfo(memInfo);
        [ort releaseSession:vocalSession];
        [ort releaseSession:accSession];
        [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];
        return NO;
    }

    STFTProcessor stft(kSpleeterNFFT, kSpleeterHop);
    const int fullBins = stft.numBins(); // 2049

    // 512 STFT frames with center=false needs (512 - 1) * 1024 + 4096 = 527,360 samples
    const int chunkSamples = (kSpleeterFrames - 1) * kSpleeterHop + kSpleeterNFFT;
    const int marginSamples = 16384; // ~0.37s context margin on each side for clean overlap
    const int stepSamples = chunkSamples - 2 * marginSamples; // ~494,592 samples (~11.2s)

    int totalChunks = (int)((totalFrames + stepSamples - 1) / stepSamples);
    BOOL success = YES;

    std::vector<float> inL(chunkSamples);
    std::vector<float> inR(chunkSamples);
    std::vector<float> inputMag((size_t)2 * kSpleeterFrames * kSpleeterBins);
    std::vector<float> vocalMag;
    std::vector<float> accMag;

    for (int chunkIdx = 0; chunkIdx < totalChunks; ++chunkIdx) {
        if (cancelFlag && *cancelFlag) {
            success = NO;
            if (error) {
                *error = [NSError errorWithDomain:@"StemSplit"
                                             code:-999
                                         userInfo:@{NSLocalizedDescriptionKey: @"Cancelled by user"}];
            }
            break;
        }

        @autoreleasepool {
            AVAudioFramePosition writeStart = (AVAudioFramePosition)chunkIdx * stepSamples;
            AVAudioFrameCount validCount = (AVAudioFrameCount)MIN((AVAudioFramePosition)stepSamples, totalFrames - writeStart);
            AVAudioFramePosition readStart = writeStart - marginSamples;

            if (![AudioFileHelper readStereoFramesFromFile:inFile
                                                startFrame:readStart
                                                frameCount:(AVAudioFrameCount)chunkSamples
                                                leftBuffer:inL.data()
                                               rightBuffer:inR.data()
                                                     error:error]) {
                success = NO;
                break;
            }

            std::vector<float> stftRL, stftIL, stftRR, stftIR;
            int nFramesL = stft.forward(inL.data(), chunkSamples, false, stftRL, stftIL);
            int nFramesR = stft.forward(inR.data(), chunkSamples, false, stftRR, stftIR);
            int nFrames = std::min({nFramesL, nFramesR, kSpleeterFrames});

            std::fill(inputMag.begin(), inputMag.end(), 0.0f);
            const size_t chStride = (size_t)kSpleeterFrames * kSpleeterBins;
            for (int t = 0; t < nFrames; ++t) {
                for (int f = 0; f < kSpleeterBins; ++f) {
                    size_t sIdx = (size_t)t * fullBins + f;
                    size_t mIdx = (size_t)t * kSpleeterBins + f;
                    inputMag[mIdx]            = std::hypot(stftRL[sIdx], stftIL[sIdx]);
                    inputMag[chStride + mIdx] = std::hypot(stftRR[sIdx], stftIR[sIdx]);
                }
            }

            if (progressBlock) {
                float p = 0.08f + 0.90f * ((float)chunkIdx / (float)totalChunks);
                progressBlock(p, [NSString stringWithFormat:@"Spleeter [%@]: segment %d / %d", ort.lastBackendName ?: @"CPU", chunkIdx + 1, totalChunks]);
            }

            if (!runSpleeterSession(api, vocalSession, memInfo, allocator, inputMag, vocalMag, error) ||
                !runSpleeterSession(api, accSession, memInfo, allocator, inputMag, accMag, error)) {
                success = NO;
                break;
            }

            // Apply Wiener soft mask for vocals; derive instrumental = original - vocal to preserve >11kHz highs
            std::vector<float> vRL(stftRL.size(), 0.0f), vIL(stftIL.size(), 0.0f);
            std::vector<float> vRR(stftRR.size(), 0.0f), vIR(stftIR.size(), 0.0f);

            const float eps = 1e-10f;
            for (int t = 0; t < nFrames; ++t) {
                for (int f = 0; f < kSpleeterBins; ++f) {
                    size_t sIdx = (size_t)t * fullBins + f;
                    size_t mIdx = (size_t)t * kSpleeterBins + f;

                    float vL = vocalMag[mIdx];
                    float aL = accMag[mIdx];
                    float maskL = (vL * vL) / (vL * vL + aL * aL + eps);
                    vRL[sIdx] = stftRL[sIdx] * maskL;
                    vIL[sIdx] = stftIL[sIdx] * maskL;

                    float vR = vocalMag[chStride + mIdx];
                    float aR = accMag[chStride + mIdx];
                    float maskR = (vR * vR) / (vR * vR + aR * aR + eps);
                    vRR[sIdx] = stftRR[sIdx] * maskR;
                    vIR[sIdx] = stftIR[sIdx] * maskR;
                }
            }

            std::vector<float> vocalOutL, vocalOutR;
            stft.inverse(vRL.data(), vIL.data(), nFrames, false, chunkSamples, vocalOutL);
            stft.inverse(vRR.data(), vIR.data(), nFrames, false, chunkSamples, vocalOutR);

            std::vector<float> instOutL(validCount), instOutR(validCount);
            std::vector<float> trimVocL(validCount), trimVocR(validCount);
            for (AVAudioFrameCount i = 0; i < validCount; ++i) {
                int srcIdx = marginSamples + (int)i;
                float vl = vocalOutL[srcIdx];
                float vr = vocalOutR[srcIdx];
                trimVocL[i] = vl;
                trimVocR[i] = vr;
                instOutL[i] = inL[srcIdx] - vl;
                instOutR[i] = inR[srcIdx] - vr;
            }

            if (![AudioFileHelper writeStereoFramesToFile:vocalFile leftBuffer:trimVocL.data() rightBuffer:trimVocR.data() frameCount:validCount error:error] ||
                ![AudioFileHelper writeStereoFramesToFile:instFile  leftBuffer:instOutL.data() rightBuffer:instOutR.data() frameCount:validCount error:error]) {
                success = NO;
                break;
            }
        }
    }

    api->ReleaseMemoryInfo(memInfo);
    [ort releaseSession:vocalSession];
    [ort releaseSession:accSession];
    [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];

    if (success && progressBlock) {
        progressBlock(1.0f, @"Done!");
    }
    return success;
}

@end
