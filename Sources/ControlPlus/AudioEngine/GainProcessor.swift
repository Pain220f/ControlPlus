import CoreAudio
import Foundation

/// Gain shared between the main thread (writer) and the real-time IO thread (reader).
/// Plain aligned 32-bit loads/stores; no locks, no allocation on the audio thread.
final class GainState {
    private let storage: UnsafeMutablePointer<Float> // [0] target, [1] current (IO thread only)

    /// `fadeIn` starts output at silence and ramps to `gain` over the first buffer, so a tap
    /// that replaces another one never overlaps it at full level.
    init(gain: Float, fadeIn: Bool = false) {
        storage = .allocate(capacity: 2)
        storage.initialize(to: Self.sanitize(gain))
        (storage + 1).initialize(to: fadeIn ? 0 : Self.sanitize(gain))
    }

    /// NaN / infinity never reach the audio thread.
    static func sanitize(_ value: Float) -> Float {
        value.isFinite ? min(max(value, 0), 1) : 0
    }

    deinit { storage.deallocate() }

    var target: Float {
        get { storage[0] }
        set { storage[0] = Self.sanitize(newValue) }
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
    /// - Parameter tapBufferCount: how many buffers the tap delivers. Taps are always the last
    ///   input streams of the aggregate, after any input streams of the output device itself
    ///   (e.g. a headset mic). Counting from the end keeps this correct even if the device adds
    ///   or removes input streams later, so device input is never played back by mistake.
    static func process(
        input: UnsafePointer<AudioBufferList>,
        output: UnsafeMutablePointer<AudioBufferList>,
        tapBufferCount: Int,
        state: GainState
    ) {
        let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outList = UnsafeMutableAudioBufferListPointer(output)
        let skipInputBuffers = max(inList.count - max(tapBufferCount, 0), 0)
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
