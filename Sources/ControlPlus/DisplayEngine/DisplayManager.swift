import AppKit
import CoreGraphics

/// Main-thread model for external display brightness. All I2C traffic goes through
/// `DDCCommandQueue`; nothing here polls.
final class DisplayManager: ObservableObject {
    struct Display: Identifiable, Equatable {
        let id: CGDirectDisplayID
        var name: String
        /// 0...1
        var brightness: Double
        var maximum: UInt16
        /// Built-in panels go through DisplayServices instead of DDC/CI.
        var isBuiltIn = false
    }

    @Published private(set) var displays: [Display] = []
    @Published private(set) var isScanning = false

    private let ddc = DDCCommandQueue()
    private var services: [CGDirectDisplayID: DDCService] = [:]
    private var isRunning = false
    private var rescanWork: DispatchWorkItem?
    private var scanGeneration = 0

    func start() {
        guard !isRunning else { return }
        isRunning = true
        CGDisplayRegisterReconfigurationCallback(displayReconfigurationCallback,
                                                 Unmanaged.passUnretained(self).toOpaque())
        rescan()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        CGDisplayRemoveReconfigurationCallback(displayReconfigurationCallback,
                                               Unmanaged.passUnretained(self).toOpaque())
        rescanWork?.cancel()
        scanGeneration += 1
        ddc.cancelWrites(except: [])
        services = [:]
        displays = []
        isScanning = false
    }

    func setBrightness(_ value: Double, for id: CGDirectDisplayID) {
        guard let index = displays.firstIndex(where: { $0.id == id }) else { return }
        guard value.isFinite else { return }
        let clamped = min(max(value, 0), 1)
        displays[index].brightness = clamped
        if displays[index].isBuiltIn {
            DisplayServices.setBrightness(id, DisplayServices.backlight(forSlider: clamped))
            return
        }
        guard let service = services[id] else { return }
        let raw = UInt16((clamped * Double(displays[index].maximum)).rounded())
        ddc.enqueueWrite(service, display: id, code: .brightness, value: raw)
    }

    /// Re-read current values (the user may have changed them with the monitor's own OSD).
    func refreshBrightness() {
        guard isRunning else { return }
        for index in displays.indices where displays[index].isBuiltIn {
            if let value = DisplayServices.brightness(displays[index].id) {
                displays[index].brightness = DisplayServices.sliderValue(forBacklight: value)
            }
        }
        guard !isScanning else { return }
        let generation = scanGeneration
        for (id, service) in services {
            ddc.run { [weak self] in
                guard let value = service.read(.brightness) else { return }
                DispatchQueue.main.async {
                    guard let self, self.scanGeneration == generation,
                          let index = self.displays.firstIndex(where: { $0.id == id }) else { return }
                    self.displays[index].brightness = Double(value.current) / Double(value.maximum)
                    self.displays[index].maximum = value.maximum
                }
            }
        }
    }

    /// Brightness-key handler. Returns true when the display under the cursor is one we
    /// control, so the key event should be swallowed.
    func handleBrightnessKey(up: Bool) -> Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }),
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let display = displays.first(where: { $0.id == number.uint32Value && !$0.isBuiltIn })
        else { return false }

        let step = 1.0 / 16.0
        let target = ((display.brightness + (up ? step : -step)) / step).rounded() * step
        setBrightness(target, for: display.id)
        return true
    }

    fileprivate func scheduleRescan() {
        guard isRunning else { return }
        rescanWork?.cancel()
        // Displays need a moment after hotplug before their DDC channel answers.
        let work = DispatchWorkItem { [weak self] in self?.rescan() }
        rescanWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func rescan() {
        guard isRunning else { return }
        scanGeneration += 1
        let generation = scanGeneration
        isScanning = true

        let names = Dictionary(NSScreen.screens.compactMap { screen -> (CGDirectDisplayID, String)? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return (number.uint32Value, screen.localizedName)
        }, uniquingKeysWith: { first, _ in first })

        // Built-in panels need no I2C probing, so they appear immediately.
        let builtIn = DisplayMatcher.onlineDisplays(builtIn: true).compactMap { id -> Display? in
            guard let value = DisplayServices.brightness(id) else { return nil }
            return Display(id: id, name: names[id] ?? "Built-in Display",
                           brightness: DisplayServices.sliderValue(forBacklight: value), maximum: 100, isBuiltIn: true)
        }
        displays = builtIn + displays.filter { !$0.isBuiltIn && !builtIn.map(\.id).contains($0.id) }

        ddc.run { [weak self] in
            let matches = DisplayMatcher.match(DisplayMatcher.externalCandidates(),
                                               to: DisplayMatcher.onlineDisplays(builtIn: false))
            var found: [(Display, DDCService)] = []
            for match in matches {
                let service = DDCService(service: match.service)
                // Probe: only displays that answer a brightness read are DDC/CI capable.
                guard let value = service.read(.brightness) else { continue }
                let display = Display(
                    id: match.displayID,
                    name: names[match.displayID] ?? match.productName ?? "External Display",
                    brightness: Double(value.current) / Double(value.maximum),
                    maximum: value.maximum
                )
                found.append((display, service))
                usleep(useconds_t(DDCCommandQueue.interCommandDelay / 1_000))
            }

            DispatchQueue.main.async {
                guard let self, self.isRunning, self.scanGeneration == generation else { return }
                self.services = Dictionary(found.map { ($0.0.id, $0.1) }, uniquingKeysWith: { first, _ in first })
                self.displays = self.displays.filter(\.isBuiltIn) + found.map(\.0).sorted { $0.name < $1.name }
                self.ddc.cancelWrites(except: Set(self.services.keys))
                self.isScanning = false
            }
        }
    }
}

private func displayReconfigurationCallback(
    _ display: CGDirectDisplayID,
    _ flags: CGDisplayChangeSummaryFlags,
    _ userInfo: UnsafeMutableRawPointer?
) {
    guard let userInfo, !flags.contains(.beginConfigurationFlag) else { return }
    let relevant: CGDisplayChangeSummaryFlags = [.addFlag, .removeFlag, .enabledFlag, .disabledFlag, .mirrorFlag, .unMirrorFlag]
    guard !flags.isDisjoint(with: relevant) else { return }
    let manager = Unmanaged<DisplayManager>.fromOpaque(userInfo).takeUnretainedValue()
    DispatchQueue.main.async { manager.scheduleRescan() }
}
