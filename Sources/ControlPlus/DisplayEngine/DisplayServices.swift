import CoreGraphics
import Foundation

/// Built-in panel brightness through the DisplayServices framework, the same path Control Center
/// and the brightness keys use, so the two stay in sync. Resolved at runtime; if it is missing
/// the built-in display is simply not shown.
enum DisplayServices {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static let getFn: GetFn? = {
        guard let handle, let symbol = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: GetFn.self)
    }()

    private static let setFn: SetFn? = {
        guard let handle, let symbol = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: SetFn.self)
    }()

    /// Lowest backlight level the slider can reach. At 0 the built-in panel's backlight switches
    /// fully off and the screen goes black; 1/16 is the dimmest step the brightness keys use
    /// before "off", so it is always visible.
    static let minimumVisibleBrightness = 1.0 / 16.0

    /// Slider position (0...1) for a backlight level; anything at or below the floor reads as 0.
    static func sliderValue(forBacklight level: Double) -> Double {
        let floor = minimumVisibleBrightness
        return min(max((level - floor) / (1 - floor), 0), 1)
    }

    /// Backlight level for a slider position: the slider's far left is the floor, never "off".
    static func backlight(forSlider value: Double) -> Double {
        let floor = minimumVisibleBrightness
        return floor + min(max(value, 0), 1) * (1 - floor)
    }

    /// 0...1, or nil when the display's brightness is not controllable this way.
    static func brightness(_ display: CGDirectDisplayID) -> Double? {
        guard let getFn else { return nil }
        var value: Float = 0
        guard getFn(display, &value) == 0 else { return nil }
        return Double(min(max(value, 0), 1))
    }

    @discardableResult
    static func setBrightness(_ display: CGDirectDisplayID, _ value: Double) -> Bool {
        guard let setFn else { return false }
        return setFn(display, Float(min(max(value, 0), 1))) == 0
    }
}
