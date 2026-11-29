import AppKit
import CoreGraphics

/// Optional interception of the hardware brightness keys (NX_KEYTYPE_BRIGHTNESS_UP / DOWN).
/// Requires Accessibility permission; only started when the user enables the toggle.
final class BrightnessKeyTap {
    // From IOKit/hidsystem/ev_keymap.h
    private static let NX_KEYTYPE_BRIGHTNESS_UP = 2
    private static let NX_KEYTYPE_BRIGHTNESS_DOWN = 3
    private static let NX_SYSDEFINED: UInt32 = 14
    private static let auxControlButtonsSubtype: Int16 = 8
    private static let keyDownState = 0x0A

    /// Called on the main thread with `up`; return true to swallow the key.
    var handler: ((Bool) -> Bool)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var swallowingKey = false

    var isRunning: Bool { tap != nil }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1) << CGEventMask(Self.NX_SYSDEFINED)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: brightnessTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        self.source = nil
    }

    deinit { stop() }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == Self.NX_SYSDEFINED,
              let nsEvent = NSEvent(cgEvent: event),
              nsEvent.subtype.rawValue == Self.auxControlButtonsSubtype
        else { return Unmanaged.passUnretained(event) }

        let data1 = nsEvent.data1
        let keyCode = (data1 & 0xFFFF_0000) >> 16
        let keyState = (data1 & 0xFF00) >> 8
        guard keyCode == Self.NX_KEYTYPE_BRIGHTNESS_UP || keyCode == Self.NX_KEYTYPE_BRIGHTNESS_DOWN
        else { return Unmanaged.passUnretained(event) }

        let up = keyCode == Self.NX_KEYTYPE_BRIGHTNESS_UP
        if keyState == Self.keyDownState {
            // Key down (and auto-repeat): step brightness if the cursor is on a DDC display.
            swallowingKey = handler?(up) == true
        }
        // Key up follows whatever its key down did, so the system never sees half a press.
        return swallowingKey ? nil : Unmanaged.passUnretained(event)
    }
}

private func brightnessTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<BrightnessKeyTap>.fromOpaque(userInfo).takeUnretainedValue()
    return tap.handle(type: type, event: event)
}
