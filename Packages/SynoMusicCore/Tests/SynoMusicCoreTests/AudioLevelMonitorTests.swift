import AudioToolbox
import CoreAudio
import XCTest
@testable import SynoMusicCore

final class AudioLevelMonitorTests: XCTestCase {
    private func makeFormat(sampleRate: Double = 44_100, channels: UInt32 = 1) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4 * channels,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4 * channels,
            mChannelsPerFrame: channels,
            mBitsPerChannel: 32,
            mReserved: 0
        )
    }

    private func feed(_ samples: [Float], into monitor: AudioLevelMonitor, channels: UInt32 = 1) {
        var samples = samples
        let format = makeFormat(channels: channels)
        monitor.prepare(format: format, maxFrames: samples.count)
        samples.withUnsafeMutableBufferPointer { buffer in
            var audioBuffer = AudioBuffer(
                mNumberChannels: channels,
                mDataByteSize: UInt32(buffer.count * MemoryLayout<Float>.size),
                mData: buffer.baseAddress
            )
            var bufferList = AudioBufferList(mNumberBuffers: 1, mBuffers: audioBuffer)
            withUnsafeMutablePointer(to: &bufferList) { pointer in
                monitor.consume(pointer, frames: buffer.count / Int(channels))
            }
        }
    }

    func testSilenceProducesZeroLevels() {
        let monitor = AudioLevelMonitor()
        let samples = [Float](repeating: 0, count: AudioLevelMonitor.fftSize * 2)
        feed(samples, into: monitor)
        let frame = monitor.snapshot()
        XCTAssertEqual(frame.bands.max() ?? 1, 0)
        XCTAssertEqual(frame.level, 0)
        XCTAssertEqual(frame.waveform.max() ?? 0, 0)
    }

    func testPureToneLightsExpectedBand() {
        let monitor = AudioLevelMonitor()
        let sampleRate = 44_100.0
        let count = AudioLevelMonitor.fftSize * 2
        let samples: [Float] = (0..<count).map { index in
            0.5 * Float(sin(2 * Double.pi * 1000 * Double(index) / sampleRate))
        }
        feed(samples, into: monitor)
        let frame = monitor.snapshot()
        let peakBand = frame.bands.indices.max(by: { frame.bands[$0] < frame.bands[$1] }) ?? 0
        XCTAssertTrue((16...19).contains(peakBand), "Expected the 1 kHz tone around band 17, got \(peakBand)")
        XCTAssertGreaterThan(frame.bands[peakBand], 0.35)
        XCTAssertGreaterThan(frame.level, 0.3)
        XCTAssertGreaterThan(frame.waveform.map { abs($0) }.max() ?? 0, 0.1)
    }
}
