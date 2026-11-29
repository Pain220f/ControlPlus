import CoreAudio
import Foundation

/// One app's volume override: a private, muted-when-tapped process tap feeding a private
/// aggregate device whose IOProc writes the gain-scaled audio to the real output device.
final class ProcessTap {
    enum TapError: LocalizedError {
        case noOutputDevice
        case tap(OSStatus)
        case aggregate(OSStatus)
        case ioProc(OSStatus)

        var errorDescription: String? {
            switch self {
            case .noOutputDevice: return "No default output device."
            case .tap(let s): return "Could not create audio tap (\(s))."
            case .aggregate(let s): return "Could not create aggregate device (\(s))."
            case .ioProc(let s): return "Could not start audio processing (\(s))."
            }
        }
    }

    let processObjects: [AudioObjectID]
    let outputDevice: AudioDeviceID

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private let gain: GainState
    private let ioQueue = DispatchQueue(label: "ControlPlus.audio.io", qos: .userInteractive)

    var targetGain: Float {
        get { gain.target }
        set { gain.target = newValue }
    }

    init(processObjects: [AudioObjectID], gain initialGain: Float, fadeIn: Bool = false) throws {
        self.processObjects = processObjects
        self.gain = GainState(gain: initialGain, fadeIn: fadeIn)
        guard let device = AudioObjects.defaultOutputDevice(), let deviceUID = AudioObjects.deviceUID(device) else {
            self.outputDevice = AudioObjectID(kAudioObjectUnknown)
            throw TapError.noOutputDevice
        }
        self.outputDevice = device

        do {
            try build(deviceUID: deviceUID)
        } catch {
            invalidate()
            throw error
        }
    }

    deinit { invalidate() }

    private func build(deviceUID: String) throws {
        let description = CATapDescription(stereoMixdownOfProcesses: processObjects)
        description.name = "Control+ volume tap"
        description.isPrivate = true
        description.muteBehavior = CATapMuteBehavior.mutedWhenTapped

        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw TapError.tap(status) }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Control+ Mixer",
            kAudioAggregateDeviceUIDKey: "ControlPlus.Aggregate.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: deviceUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: deviceUID],
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                ],
            ],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID)
        guard status == noErr else { throw TapError.aggregate(status) }

        // The aggregate's input list is the output device's own input streams (headset mics etc.)
        // followed by the tap's stream(s).
        let aggregateInputs = AudioObjects.streamCount(aggregateID, scope: kAudioObjectPropertyScopeInput)
        let deviceInputs = AudioObjects.streamCount(outputDevice, scope: kAudioObjectPropertyScopeInput)
        let tapStreams = max(aggregateInputs - deviceInputs, 1)

        let gain = self.gain
        status = AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, ioQueue) { _, input, _, output, _ in
            GainProcessor.process(input: input, output: output, tapBufferCount: tapStreams, state: gain)
        }
        guard status == noErr, let ioProcID else { throw TapError.ioProc(status) }

        // Tell the HAL this IOProc only reads the tap, so it never starts the output device's
        // microphone (no mic indicator, no Bluetooth switch to headset/call mode).
        Self.useOnlyTrailingInputs(aggregateID, ioProc: ioProcID, total: aggregateInputs, used: tapStreams)

        status = AudioDeviceStart(aggregateID, ioProcID)
        guard status == noErr else { throw TapError.ioProc(status) }
    }

    /// Marks every input stream except the last `used` ones as unused for `ioProc`.
    /// Best effort: if the HAL rejects it, audio still works, it just keeps those streams running.
    private static func useOnlyTrailingInputs(_ device: AudioDeviceID, ioProc: AudioDeviceIOProcID, total: Int, used: Int) {
        guard total > used else { return }
        let flagsOffset = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn)!
        let size = flagsOffset + MemoryLayout<UInt32>.stride * total
        let raw = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<AudioHardwareIOProcStreamUsage>.alignment)
        defer { raw.deallocate() }

        let usage = raw.bindMemory(to: AudioHardwareIOProcStreamUsage.self, capacity: 1)
        usage.pointee.mIOProc = unsafeBitCast(ioProc, to: UnsafeMutableRawPointer.self)
        usage.pointee.mNumberStreams = UInt32(total)
        let flags = (raw + flagsOffset).bindMemory(to: UInt32.self, capacity: total)
        for i in 0..<total { flags[i] = i >= total - used ? 1 : 0 }

        var address = AudioObjects.address(kAudioDevicePropertyIOProcStreamUsage, scope: kAudioObjectPropertyScopeInput)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(size), raw)
    }

    /// Stops audio and destroys the aggregate device and tap. Destroying the tap unmutes the app.
    func invalidate() {
        if let ioProcID {
            AudioDeviceStop(aggregateID, ioProcID)
            AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
            self.ioProcID = nil
        }
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }
}
