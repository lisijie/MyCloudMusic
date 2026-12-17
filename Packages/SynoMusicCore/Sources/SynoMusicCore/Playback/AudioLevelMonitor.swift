import Accelerate
import AudioToolbox
import CoreAudio
import Foundation

/// A snapshot of the current audio signal, produced from decoded PCM samples
/// captured by the player's audio processing tap.
public struct AudioLevelFrame: Sendable {
    /// Log-spaced frequency band levels, each in `0...1`.
    public let bands: [Float]
    /// Down-sampled time-domain waveform samples in roughly `-1...1`.
    public let waveform: [Float]
    /// Overall RMS level in `0...1`.
    public let level: Float

    public init(bands: [Float], waveform: [Float], level: Float) {
        self.bands = bands
        self.waveform = waveform
        self.level = level
    }

    public static let empty = AudioLevelFrame(
        bands: [Float](repeating: 0, count: AudioLevelMonitor.bandCount),
        waveform: [Float](repeating: 0, count: AudioLevelMonitor.waveformCount),
        level: 0
    )
}

/// Thread-safe bridge between the real-time audio tap and the SwiftUI
/// visualizer. The audio thread writes small snapshots at FFT-block rate; the
/// UI polls `snapshot()` from its display-link driven `TimelineView`.
public final class AudioLevelMonitor: @unchecked Sendable {
    public static let bandCount = 32
    public static let waveformCount = 128
    static let fftSize = 2048
    private static let log2n = vDSP_Length(11)

    private let frameLock = NSLock()
    private var latestFrame = AudioLevelFrame.empty

    /// Guards the analysis buffers that are written by the audio render thread.
    private let analysisLock = NSLock()
    private var sampleRate: Double = 44_100
    private var isFloat32 = true
    private var isSigned16 = false
    private var isNonInterleaved = false
    private var channelsPerFrame = 1
    private var isPrepared = false
    private var fftSetup: FFTSetup?
    private var window: [Float] = []
    private var accumulator: [Float] = []
    private var realBuffer: [Float] = []
    private var imagBuffer: [Float] = []
    private var powerBuffer: [Float] = []
    private var bandLowerBins: [Int] = []
    private var bandUpperBins: [Int] = []
    private var smoothedBands: [Float] = []
    private var smoothedLevel: Float = 0
    private var waveformBuffer: [Float] = []

    public init() {}

    public func snapshot() -> AudioLevelFrame {
        frameLock.lock()
        defer { frameLock.unlock() }
        return latestFrame
    }

    /// Publishes an all-zero frame (for example while loading a new track).
    public func reset() {
        publish(.empty)
    }

    private func publish(_ frame: AudioLevelFrame) {
        frameLock.lock()
        latestFrame = frame
        frameLock.unlock()
    }

    // MARK: - Audio thread

    func prepare(format: AudioStreamBasicDescription, maxFrames: Int) {
        analysisLock.lock()
        defer { analysisLock.unlock() }

        sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 44_100
        let bits = Int(format.mBitsPerChannel)
        let flags = format.mFormatFlags
        isFloat32 = (flags & kAudioFormatFlagIsFloat) != 0 && bits == 32
        isSigned16 = (flags & kAudioFormatFlagIsSignedInteger) != 0 && bits == 16
        isNonInterleaved = (flags & kAudioFormatFlagIsNonInterleaved) != 0
        channelsPerFrame = max(1, Int(format.mChannelsPerFrame))

        if fftSetup == nil {
            fftSetup = vDSP_create_fftsetup(Self.log2n, FFTRadix(kFFTRadix2))
        }
        if window.count != Self.fftSize {
            window = vDSP.window(
                ofType: Float.self,
                usingSequence: .hanningDenormalized,
                count: Self.fftSize,
                isHalfWindow: false
            )
        }
        if realBuffer.count != Self.fftSize {
            realBuffer = [Float](repeating: 0, count: Self.fftSize)
            imagBuffer = [Float](repeating: 0, count: Self.fftSize)
            powerBuffer = [Float](repeating: 0, count: Self.fftSize / 2)
        }
        if accumulator.capacity < Self.fftSize * 2 + maxFrames {
            accumulator.reserveCapacity(Self.fftSize * 2 + maxFrames)
        }
        accumulator.removeAll(keepingCapacity: true)

        if smoothedBands.count != Self.bandCount {
            smoothedBands = [Float](repeating: 0, count: Self.bandCount)
        } else {
            for index in smoothedBands.indices { smoothedBands[index] = 0 }
        }
        if waveformBuffer.count != Self.waveformCount {
            waveformBuffer = [Float](repeating: 0, count: Self.waveformCount)
        } else {
            for index in waveformBuffer.indices { waveformBuffer[index] = 0 }
        }
        smoothedLevel = 0

        makeBandBins()
        isPrepared = true
    }

    private func makeBandBins() {
        bandLowerBins = [Int](repeating: 0, count: Self.bandCount)
        bandUpperBins = [Int](repeating: 1, count: Self.bandCount)
        let minFrequency = 40.0
        let maxFrequency = max(minFrequency * 2, min(sampleRate * 0.45, 16_000))
        let ratio = pow(maxFrequency / minFrequency, 1.0 / Double(Self.bandCount))
        let binWidth = sampleRate / Double(Self.fftSize)
        let lastBin = Self.fftSize / 2 - 1

        for band in 0..<Self.bandCount {
            let lowFrequency = minFrequency * pow(ratio, Double(band))
            let highFrequency = minFrequency * pow(ratio, Double(band + 1))
            let lower = min(lastBin, max(1, Int(lowFrequency / binWidth)))
            let upper = min(lastBin + 1, max(lower + 1, Int(ceil(highFrequency / binWidth))))
            bandLowerBins[band] = lower
            bandUpperBins[band] = upper
        }
    }

    func unprepare() {
        analysisLock.lock()
        isPrepared = false
        accumulator.removeAll(keepingCapacity: true)
        analysisLock.unlock()
        publish(.empty)
    }

    /// Consumes decoded PCM from the audio processing tap.
    func consume(_ bufferList: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        guard frames > 0 else { return }
        analysisLock.lock()
        defer { analysisLock.unlock() }
        guard isPrepared else { return }

        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        guard let raw = buffers.first?.mData else { return }

        if isFloat32 {
            let samples = raw.assumingMemoryBound(to: Float.self)
            let stride = (!isNonInterleaved && channelsPerFrame > 1) ? channelsPerFrame : 1
            if stride == 1 {
                for index in 0..<frames { accumulator.append(samples[index]) }
            } else {
                for index in 0..<frames { accumulator.append(samples[index * stride]) }
            }
        } else if isSigned16 {
            let samples = raw.assumingMemoryBound(to: Int16.self)
            let stride = (!isNonInterleaved && channelsPerFrame > 1) ? channelsPerFrame : 1
            let scale = Float(1.0 / 32_768.0)
            for index in 0..<frames {
                accumulator.append(Float(samples[index * stride]) * scale)
            }
        } else {
            // A PCM format we do not understand: leave the visualizer idle.
            return
        }

        while accumulator.count >= Self.fftSize {
            accumulator.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                process(block: base)
            }
            accumulator.removeFirst(Self.fftSize)
            publish(AudioLevelFrame(
                bands: smoothedBands,
                waveform: waveformBuffer,
                level: smoothedLevel
            ))
        }
    }

    private func process(block: UnsafePointer<Float>) {
        guard let setup = fftSetup else { return }
        let count = Self.fftSize

        realBuffer.withUnsafeMutableBufferPointer { real in
            imagBuffer.withUnsafeMutableBufferPointer { imag in
                window.withUnsafeBufferPointer { windowBuffer in
                    vDSP_vmul(
                        block, 1, windowBuffer.baseAddress!, 1,
                        real.baseAddress!, 1, vDSP_Length(count)
                    )
                }
                vDSP_vclr(imag.baseAddress!, 1, vDSP_Length(count))

                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imag.baseAddress!)
                vDSP_fft_zip(setup, &split, 1, Self.log2n, FFTDirection(FFT_FORWARD))
                powerBuffer.withUnsafeMutableBufferPointer { power in
                    vDSP_zvmags(&split, 1, power.baseAddress!, 1, vDSP_Length(count / 2))
                }
            }
        }

        // Band levels: peak bin in each log-spaced band, converted to dB and
        // mapped from the -66 dB floor up to full scale.
        let amplitudeScale = 4.0 / Float(count)
        for band in 0..<Self.bandCount {
            let lower = bandLowerBins[band]
            let upper = bandUpperBins[band]
            var peakPower: Float = 0
            if lower < upper {
                for bin in lower..<upper where powerBuffer[bin] > peakPower {
                    peakPower = powerBuffer[bin]
                }
            }
            let amplitude = sqrt(peakPower) * amplitudeScale
            let decibels = 20 * log10f(amplitude + 1e-7)
            let target = min(1, max(0, (decibels + 66) / 66))
            let previous = smoothedBands[band]
            let next = target > previous
                ? previous + (target - previous) * 0.6
                : previous * 0.84
            smoothedBands[band] = next < 0.001 ? 0 : next
        }

        // Overall RMS level.
        var rms: Float = 0
        vDSP_rmsqv(block, 1, &rms, vDSP_Length(count))
        let rmsDb = 20 * log10f(max(rms, 1e-7))
        let targetLevel = min(1, max(0, (rmsDb + 60) / 60))
        smoothedLevel = targetLevel > smoothedLevel
            ? smoothedLevel + (targetLevel - smoothedLevel) * 0.5
            : smoothedLevel * 0.86

        // Time-domain waveform for the wave style: 128 evenly spaced samples
        // from the most recent 2048-sample window.
        let step = max(1, count / Self.waveformCount)
        for index in 0..<Self.waveformCount {
            waveformBuffer[index] = block[index * step]
        }
    }
}
