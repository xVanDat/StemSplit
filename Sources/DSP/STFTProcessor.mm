#import "STFTProcessor.h"
#import <Accelerate/Accelerate.h>
#include <cmath>
#include <cstring>
#include <algorithm>

STFTProcessor::STFTProcessor(int nFFT, int hopLength)
    : _nFFT(nFFT), _hopLength(hopLength), _halfN(nFFT / 2), _fwdSetup(nullptr), _invSetup(nullptr) {
    _fwdSetup = vDSP_DFT_zrop_CreateSetup(nullptr, (vDSP_Length)_nFFT, vDSP_DFT_FORWARD);
    _invSetup = vDSP_DFT_zrop_CreateSetup(nullptr, (vDSP_Length)_nFFT, vDSP_DFT_INVERSE);

    // Periodic Hann window matching torch.hann_window(nFFT, periodic=True)
    _window.resize(_nFFT);
    const double twoPiOverN = 2.0 * M_PI / (double)_nFFT;
    for (int i = 0; i < _nFFT; ++i) {
        _window[i] = (float)(0.5 * (1.0 - std::cos(twoPiOverN * (double)i)));
    }
}

STFTProcessor::~STFTProcessor() {
    if (_fwdSetup) {
        vDSP_DFT_DestroySetup((vDSP_DFT_Setup)_fwdSetup);
        _fwdSetup = nullptr;
    }
    if (_invSetup) {
        vDSP_DFT_DestroySetup((vDSP_DFT_Setup)_invSetup);
        _invSetup = nullptr;
    }
}

int STFTProcessor::forward(const float *samples,
                           int numSamples,
                           bool center,
                           std::vector<float> &outReal,
                           std::vector<float> &outImag) const {
    if (!_fwdSetup || numSamples <= 0) return 0;

    std::vector<float> padded;
    const float *src = samples;
    int srcLen = numSamples;

    if (center) {
        int pad = _halfN;
        srcLen = numSamples + 2 * pad;
        padded.assign(srcLen, 0.0f);
        // Reflect padding at edges (matches torch.stft center=True, pad_mode='reflect')
        for (int i = 0; i < pad; ++i) {
            int idx = std::min(pad - i, numSamples - 1);
            padded[i] = samples[std::max(0, idx)];
        }
        std::memcpy(padded.data() + pad, samples, (size_t)numSamples * sizeof(float));
        for (int i = 0; i < pad; ++i) {
            int idx = numSamples - 2 - i;
            padded[pad + numSamples + i] = samples[std::max(0, std::min(idx, numSamples - 1))];
        }
        src = padded.data();
    }

    int numFrames = (srcLen >= _nFFT) ? (1 + (srcLen - _nFFT) / _hopLength) : 0;
    if (numFrames <= 0) return 0;

    int bins = numBins();
    outReal.assign((size_t)numFrames * bins, 0.0f);
    outImag.assign((size_t)numFrames * bins, 0.0f);

    std::vector<float> windowed(_nFFT);
    std::vector<float> inReal(_halfN);
    std::vector<float> inImag(_halfN);
    std::vector<float> dftReal(_halfN);
    std::vector<float> dftImag(_halfN);

    for (int f = 0; f < numFrames; ++f) {
        const float *framePtr = src + (size_t)f * _hopLength;
        vDSP_vmul(framePtr, 1, _window.data(), 1, windowed.data(), 1, (vDSP_Length)_nFFT);

        // Pack even/odd into split complex
        for (int k = 0; k < _halfN; ++k) {
            inReal[k] = windowed[2 * k];
            inImag[k] = windowed[2 * k + 1];
        }

        vDSP_DFT_Execute((vDSP_DFT_Setup)_fwdSetup,
                         inReal.data(), inImag.data(),
                         dftReal.data(), dftImag.data());

        // vDSP_DFT_zrop forward output is 2x standard mathematical DFT
        float *dstR = outReal.data() + (size_t)f * bins;
        float *dstI = outImag.data() + (size_t)f * bins;

        dstR[0] = dftReal[0] * 0.5f;
        dstI[0] = 0.0f;
        dstR[_halfN] = dftImag[0] * 0.5f;
        dstI[_halfN] = 0.0f;

        for (int k = 1; k < _halfN; ++k) {
            dstR[k] = dftReal[k] * 0.5f;
            dstI[k] = dftImag[k] * 0.5f;
        }
    }

    return numFrames;
}

void STFTProcessor::inverse(const float *inReal,
                            const float *inImag,
                            int numFrames,
                            bool center,
                            int expectedSamples,
                            std::vector<float> &outSamples) const {
    if (!_invSetup || numFrames <= 0) {
        outSamples.assign(std::max(0, expectedSamples), 0.0f);
        return;
    }

    int bins = numBins();
    int fullLen = (numFrames - 1) * _hopLength + _nFFT;
    std::vector<float> accum(fullLen, 0.0f);
    std::vector<float> winSum(fullLen, 0.0f);

    std::vector<float> specR(_halfN);
    std::vector<float> specI(_halfN);
    std::vector<float> timeR(_halfN);
    std::vector<float> timeI(_halfN);
    std::vector<float> frame(_nFFT);

    const float invScale = 1.0f / (float)_nFFT;

    for (int f = 0; f < numFrames; ++f) {
        const float *srcR = inReal + (size_t)f * bins;
        const float *srcI = inImag + (size_t)f * bins;

        // Pack DC in specR[0], Nyquist in specI[0]
        specR[0] = srcR[0];
        specI[0] = srcR[_halfN];
        for (int k = 1; k < _halfN; ++k) {
            specR[k] = srcR[k];
            specI[k] = srcI[k];
        }

        vDSP_DFT_Execute((vDSP_DFT_Setup)_invSetup,
                         specR.data(), specI.data(),
                         timeR.data(), timeI.data());

        // Unpack even/odd and scale by 1/N
        for (int k = 0; k < _halfN; ++k) {
            frame[2 * k]     = timeR[k] * invScale;
            frame[2 * k + 1] = timeI[k] * invScale;
        }

        int offset = f * _hopLength;
        for (int n = 0; n < _nFFT; ++n) {
            float w = _window[n];
            accum[offset + n]  += frame[n] * w;
            winSum[offset + n] += w * w;
        }
    }

    for (int i = 0; i < fullLen; ++i) {
        if (winSum[i] > 1e-8f) {
            accum[i] /= winSum[i];
        }
    }

    int start = center ? _halfN : 0;
    int avail = std::max(0, fullLen - (center ? _nFFT : 0));
    int outLen = (expectedSamples > 0) ? expectedSamples : avail;

    outSamples.assign(outLen, 0.0f);
    int copyLen = std::min(outLen, std::max(0, fullLen - start));
    if (copyLen > 0) {
        std::memcpy(outSamples.data(), accum.data() + start, (size_t)copyLen * sizeof(float));
    }
}
