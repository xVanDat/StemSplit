#import <Foundation/Foundation.h>
#include <vector>

NS_ASSUME_NONNULL_BEGIN

/// Hardware-accelerated STFT / iSTFT using Apple Accelerate (vDSP_DFT_zrop).
/// Supports n_fft = 4096 (Spleeter) and n_fft = 7680 = 15 * 512 (MDX-Net) natively.
class STFTProcessor {
public:
    STFTProcessor(int nFFT, int hopLength);
    ~STFTProcessor();

    int nFFT() const { return _nFFT; }
    int hopLength() const { return _hopLength; }
    int numBins() const { return _nFFT / 2 + 1; }

    /// Forward STFT on a single mono channel.
    /// If center == true, reflects/zero-pads nFFT/2 samples on both sides.
    /// Output layout: [numFrames * numBins] for both outReal and outImag.
    int forward(const float *samples,
                int numSamples,
                bool center,
                std::vector<float> &outReal,
                std::vector<float> &outImag) const;

    /// Inverse STFT from [numFrames * numBins] real & imag arrays.
    /// If center == true, trims nFFT/2 samples from both ends.
    void inverse(const float *inReal,
                 const float *inImag,
                 int numFrames,
                 bool center,
                 int expectedSamples,
                 std::vector<float> &outSamples) const;

private:
    int _nFFT;
    int _hopLength;
    int _halfN;
    void *_fwdSetup;
    void *_invSetup;
    std::vector<float> _window;
};

NS_ASSUME_NONNULL_END
