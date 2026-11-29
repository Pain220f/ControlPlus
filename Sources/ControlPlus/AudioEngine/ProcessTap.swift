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

    init(processObjects: [AudioObjectID], gain initialGain: Float) throws {
        self.processObjects = processObjects
        self.gain = GainState(gain: initialGain)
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

        // The aggregate's input list starts with the output device's own input streams
        // (headset mics etc.); the tap's stream follows them.
        let skip = AudioObjects.streamCount(outputDevice, scope: kAudioObjectPropertyScopeInput)
        let gain = self.gain
        status = AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, ioQueue) { _, input, _, output, _ in
            GainProcessor.process(input: input, output: output, skipInputBuffers: skip, state: gain)
        }
        guard status == noErr, let ioProcID else { throw TapError.ioProc(status) }

        status = AudioDeviceStart(aggregateID, ioProcID)
        guard status == noErr else { throw TapError.ioProc(status) }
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
