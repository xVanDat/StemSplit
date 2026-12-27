#import "MDXNetEngine.h"
#import "ORTContext.h"
#import "../DSP/STFTProcessor.h"
#import "../Audio/AudioFileHelper.h"
#include <vector>
#include <cmath>
#include <algorithm>

// Standard UVR-MDX-NET-Inst_HQ_3 / UVR_MDXNET_KARA_2 parameters
static const int kMDXNFFT = 7680; // 15 * 512 (natively supported by vDSP_DFT_zrop)
static const int kMDXHop  = 1024;
static const int kMDXDimF = 3072;
static const int kMDXDimT = 256;

@interface MDXNetEngine ()
@property (nonatomic, copy) NSString *modelPath;
@property (nonatomic, assign) BOOL outputsInstrumental;
@end

@implementation MDXNetEngine

- (instancetype)initWithModelPath:(NSString *)modelPath
         modelOutputsInstrumental:(BOOL)outputsInstrumental {
    self = [super init];
    if (self) {
        _modelPath = [modelPath copy];
        _outputsInstrumental = outputsInstrumental;
    }
    return self;
}

- (StemEngineType)engineType {
    return StemEngineTypeMDXNet;
}

- (NSString *)displayName {
    return @"UVR-MDX-NET (High Quality)";
}

static bool runMDXSession(const OrtApi *api,
                          OrtSession *session,
                          OrtMemoryInfo *memInfo,
                          OrtAllocator *allocator,
                          std::vector<float> &inputData,
                          std::vector<float> &outputData,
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

    int64_t shape[4] = {1, 4, kMDXDimF, kMDXDimT};
    OrtValue *inTensor = NULL;
    st = api->CreateTensorWithDataAsOrtValue(memInfo,
                                             inputData.data(),
                                             inputData.size() * sizeof(float),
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

    size_t elemCount = (size_t)1 * 4 * kMDXDimF * kMDXDimT;
    outputData.assign(outPtr, outPtr + elemCount);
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

    NSURL *tempInURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"stemsplit_mdx_in.wav"]];
    AVAudioFramePosition totalFrames = [AudioFileHelper convertToStandardWAV:inputURL outputURL:tempInURL error:error];
    if (totalFrames <= 0) return NO;

    AVAudioFile *inFile = [[AVAudioFile alloc] initForReading:tempInURL error:error];
    if (!inFile) {
        [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];
        return NO;
    }

    if (progressBlock) progressBlock(0.06f, @"Loading UVR-MDX-NET ONNX model...");

    ORTContext *ort = [ORTContext sharedContext];
    const OrtApi *api = ort.api;

    OrtSession *session = [ort createSessionWithModelPath:self.modelPath error:error];
    if (!session) {
        [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];
        return NO;
    }

    OrtMemoryInfo *memInfo = NULL;
    OrtAllocator *allocator = NULL;
    OrtStatus *memSt = api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memInfo);
    if (memSt) {
        if (error) *error = [ORTContext errorFromOrtStatus:memSt api:api];
        else api->ReleaseStatus(memSt);
        [ort releaseSession:session];
        [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];
        return NO;
    }
    OrtStatus *allocSt = api->GetAllocatorWithDefaultOptions(&allocator);
    if (allocSt) {
        if (error) *error = [ORTContext errorFromOrtStatus:allocSt api:api];
        else api->ReleaseStatus(allocSt);
        api->ReleaseMemoryInfo(memInfo);
        [ort releaseSession:session];
        [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];
        return NO;
    }

    AVAudioFile *vocalFile = [AudioFileHelper createOutputWAVAtURL:vocalURL error:error];
    AVAudioFile *instFile  = [AudioFileHelper createOutputWAVAtURL:instURL error:error];
    if (!vocalFile || !instFile) {
        api->ReleaseMemoryInfo(memInfo);
        [ort releaseSession:session];
        [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];
        return NO;
    }

    STFTProcessor stft(kMDXNFFT, kMDXHop);
    const int fullBins = stft.numBins(); // 3841

    // With center=true, (dim_t - 1) * hop produces exactly dim_t = 256 frames (~5.92 seconds)
    const int chunkSamples = (kMDXDimT - 1) * kMDXHop; // 261,120 samples
    const int marginSamples = 11025;                   // 0.25s margin on each side (~10% fewer chunks)
    const int stepSamples = chunkSamples - 2 * marginSamples; // 239,070 samples (~5.42s)
    NSString *backendTag = ort.lastBackendName ?: @"CPU";

    int totalChunks = (int)((totalFrames + stepSamples - 1) / stepSamples);
    BOOL success = YES;

    std::vector<float> inL(chunkSamples);
    std::vector<float> inR(chunkSamples);
    std::vector<float> inputTensor((size_t)4 * kMDXDimF * kMDXDimT);
    std::vector<float> outputTensor;

    const size_t planeStride = (size_t)kMDXDimF * kMDXDimT;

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
            int nFramesL = stft.forward(inL.data(), chunkSamples, true, stftRL, stftIL);
            int nFramesR = stft.forward(inR.data(), chunkSamples, true, stftRR, stftIR);
            int nFrames = std::min({nFramesL, nFramesR, kMDXDimT});

            // Pack [1, 4, dim_f, dim_t]: ch0=L_re, ch1=L_im, ch2=R_re, ch3=R_im
            std::fill(inputTensor.begin(), inputTensor.end(), 0.0f);
            for (int f = 0; f < kMDXDimF; ++f) {
                for (int t = 0; t < nFrames; ++t) {
                    size_t sIdx = (size_t)t * fullBins + f;
                    size_t oIdx = (size_t)f * kMDXDimT + t;
                    inputTensor[0 * planeStride + oIdx] = stftRL[sIdx];
                    inputTensor[1 * planeStride + oIdx] = stftIL[sIdx];
                    inputTensor[2 * planeStride + oIdx] = stftRR[sIdx];
                    inputTensor[3 * planeStride + oIdx] = stftIR[sIdx];
                }
            }

            if (progressBlock) {
                float p = 0.08f + 0.90f * ((float)chunkIdx / (float)totalChunks);
                progressBlock(p, [NSString stringWithFormat:@"MDX-Net [%@]: segment %d / %d", backendTag, chunkIdx + 1, totalChunks]);
            }

            if (!runMDXSession(api, session, memInfo, allocator, inputTensor, outputTensor, error)) {
                success = NO;
                break;
            }

            // Unpack predicted complex spectrogram [1, 4, dim_f, dim_t] -> [nFrames * fullBins]
            std::vector<float> outRL((size_t)nFrames * fullBins, 0.0f);
            std::vector<float> outIL((size_t)nFrames * fullBins, 0.0f);
            std::vector<float> outRR((size_t)nFrames * fullBins, 0.0f);
            std::vector<float> outIR((size_t)nFrames * fullBins, 0.0f);

            for (int f = 0; f < kMDXDimF; ++f) {
                for (int t = 0; t < nFrames; ++t) {
                    size_t sIdx = (size_t)t * fullBins + f;
                    size_t oIdx = (size_t)f * kMDXDimT + t;
                    outRL[sIdx] = outputTensor[0 * planeStride + oIdx];
                    outIL[sIdx] = outputTensor[1 * planeStride + oIdx];
                    outRR[sIdx] = outputTensor[2 * planeStride + oIdx];
                    outIR[sIdx] = outputTensor[3 * planeStride + oIdx];
                }
            }

            std::vector<float> predL, predR;
            stft.inverse(outRL.data(), outIL.data(), nFrames, true, chunkSamples, predL);
            stft.inverse(outRR.data(), outIR.data(), nFrames, true, chunkSamples, predR);

            std::vector<float> trimVocL(validCount), trimVocR(validCount);
            std::vector<float> trimInstL(validCount), trimInstR(validCount);
            for (AVAudioFrameCount i = 0; i < validCount; ++i) {
                int srcIdx = marginSamples + (int)i;
                float origL = inL[srcIdx];
                float origR = inR[srcIdx];
                float pL = predL[srcIdx];
                float pR = predR[srcIdx];

                if (self.outputsInstrumental) {
                    trimInstL[i] = pL;
                    trimInstR[i] = pR;
                    trimVocL[i]  = origL - pL;
                    trimVocR[i]  = origR - pR;
                } else {
                    trimVocL[i]  = pL;
                    trimVocR[i]  = pR;
                    trimInstL[i] = origL - pL;
                    trimInstR[i] = origR - pR;
                }
            }

            if (![AudioFileHelper writeStereoFramesToFile:vocalFile leftBuffer:trimVocL.data() rightBuffer:trimVocR.data() frameCount:validCount error:error] ||
                ![AudioFileHelper writeStereoFramesToFile:instFile  leftBuffer:trimInstL.data() rightBuffer:trimInstR.data() frameCount:validCount error:error]) {
                success = NO;
                break;
            }
        }
    }

    api->ReleaseMemoryInfo(memInfo);
    [ort releaseSession:session];
    [[NSFileManager defaultManager] removeItemAtURL:tempInURL error:nil];

    if (success && progressBlock) {
        progressBlock(1.0f, @"Done!");
    }
    return success;
}

@end
