import AVFoundation
import Foundation
import MediaToolbox

/// Creates an `MTAudioProcessingTap` that forwards decoded PCM frames into an
/// `AudioLevelMonitor`. The tap is installed on an `AVPlayerItem` through its
/// audio mix, so the levels come from the actual audio being played.
enum AudioLevelTap {
    static func make(monitor: AudioLevelMonitor) -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passUnretained(monitor).toOpaque(),
            init: levelTapInit,
            finalize: levelTapFinalize,
            prepare: levelTapPrepare,
            unprepare: levelTapUnprepare,
            process: levelTapProcess
        )
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tap
        )
        return status == noErr ? tap : nil
    }
}

private func levelMonitor(for tap: MTAudioProcessingTap) -> AudioLevelMonitor? {
    let storage = MTAudioProcessingTapGetStorage(tap)
    return Unmanaged<AudioLevelMonitor>.fromOpaque(storage).takeUnretainedValue()
}

private func levelTapInit(
    _ tap: MTAudioProcessingTap,
    _ clientInfo: UnsafeMutableRawPointer?,
    _ tapStorageOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>
) {
    tapStorageOut.pointee = clientInfo
}

private func levelTapFinalize(_ tap: MTAudioProcessingTap) {}

private func levelTapPrepare(
    _ tap: MTAudioProcessingTap,
    _ maxFrames: CMItemCount,
    _ processingFormat: UnsafePointer<AudioStreamBasicDescription>
) {
    levelMonitor(for: tap)?.prepare(format: processingFormat.pointee, maxFrames: Int(maxFrames))
}

private func levelTapUnprepare(_ tap: MTAudioProcessingTap) {
    levelMonitor(for: tap)?.unprepare()
}

private func levelTapProcess(
    _ tap: MTAudioProcessingTap,
    _ numberFrames: CMItemCount,
    _ flags: MTAudioProcessingTapFlags,
    _ bufferListInOut: UnsafeMutablePointer<AudioBufferList>,
    _ numberFramesOut: UnsafeMutablePointer<CMItemCount>,
    _ flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>
) {
    var timeRange = CMTimeRange.zero
    let status = MTAudioProcessingTapGetSourceAudio(
        tap,
        numberFrames,
        bufferListInOut,
        flagsOut,
        &timeRange,
        numberFramesOut
    )
    guard status == noErr else { return }
    levelMonitor(for: tap)?.consume(bufferListInOut, frames: Int(numberFramesOut.pointee))
}
