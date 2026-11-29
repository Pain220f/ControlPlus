import CoreAudio
import Foundation

/// Gain shared between the main thread (writer) and the real-time IO thread (reader).
/// Plain aligned 32-bit loads/stores; no locks, no allocation on the audio thread.
final class GainState {
    private let storage: UnsafeMutablePointer<Float> // [0] target, [1] current (IO thread only)

    init(gain: Float) {
        storage = .allocate(capacity: 2)
        storage.initialize(repeating: gain, count: 2)
    }

    deinit { storage.deallocate() }

    var target: Float {
        get { storage[0] }
        set { storage[0] = min(max(newValue, 0), 1) }
    }

    fileprivate var current: Float {
        get { storage[1] }
        set { storage[1] = newValue }
    }
}

enum GainProcessor {
    /// Copies the tap's audio to the output device with a per-sample linear gain ramp from the
    /// previous gain to the target, so slider moves and mute never click.
    ///
    /// - Parameter skipInputBuffers: input buffers that belong to the output device's own input
    ///   streams (e.g. a headset mic); the tap's buffers come after them.
    static func process(
        input: UnsafePointer<AudioBufferList>,
        output: UnsafeMutablePointer<AudioBufferList>,
        skipInputBuffers: Int,
        state: GainState
    ) {
        let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outList = UnsafeMutableAudioBufferListPointer(output)
        let tapBuffers = inList.count - skipInputBuffers
        let target = state.target
        let start = state.current
        var end = target
        var outputChannel = 0

        for o in 0..<outList.count {
            let buffer = outList[o]
            guard let raw = buffer.mData else { continue }
            let channels = max(Int(buffer.mNumberChannels), 1)
            let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels)
            defer { outputChannel += channels }

            guard tapBuffers > 0, frames > 0 else {
                memset(raw, 0, Int(buffer.mDataByteSize))
                continue
            }

            let out = raw.assumingMemoryBound(to: Float.self)
            let step = (target - start) / Float(frames)
            var gain = start
            for frame in 0..<frames {
                gain += step
                for channel in 0..<channels {
                    out[frame * channels + channel] =
                        sample(inList, skip: skipInputBuffers, count: tapBuffers,
                               frame: frame, channel: outputChannel + channel) * gain
                }
            }
            end = gain
        }
        state.current = abs(target - end) < 1e-5 ? target : end
    }

    @inline(__always)
    private static func sample(
        _ list: UnsafeMutableAudioBufferListPointer,
        skip: Int,
        count: Int,
        frame: Int,
        channel: Int
    ) -> Float {
        if count == 1 {
            // Interleaved tap stream (the stereo mixdown is normally delivered this way).
            let buffer = list[skip]
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { return 0 }
            guard frame < Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels) else { return 0 }
            return data[frame * channels + channel % channels]
        }
        // Non-interleaved: one buffer per channel.
        let buffer = list[skip + channel % count]
        let channels = max(Int(buffer.mNumberChannels), 1)
        guard let data = buffer.mData?.assumingMemoryBound(to: Float.self),
              frame < Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels) else { return 0 }
        return data[frame * channels]
    }
}
