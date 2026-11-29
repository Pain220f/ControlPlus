import Foundation

/// System Audio Recording (TCC service `kTCCServiceAudioCapture`) status.
///
/// macOS has no public API to query this permission, and a tap created without it silently
/// delivers zeros while still muting the app. To avoid silencing apps, the status is checked
/// through the TCC framework's preflight/request calls, resolved at runtime. If those are not
/// available the app falls back to letting Core Audio prompt on first tap creation.
enum AudioCapturePermission {
    enum Status { case authorized, denied, unknown }

    private static let service = "kTCCServiceAudioCapture" as CFString

    private typealias PreflightFn = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias RequestFn = @convention(c) (CFString, CFDictionary?, @convention(block) (Bool) -> Void) -> Void

    private static let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)

    private static let preflightFn: PreflightFn? = {
        guard let handle, let symbol = dlsym(handle, "TCCAccessPreflight") else { return nil }
        return unsafeBitCast(symbol, to: PreflightFn.self)
    }()

    private static let requestFn: RequestFn? = {
        guard let handle, let symbol = dlsym(handle, "TCCAccessRequest") else { return nil }
        return unsafeBitCast(symbol, to: RequestFn.self)
    }()

    static var isQueryable: Bool { preflightFn != nil && requestFn != nil }

    static func status() -> Status {
        guard let preflightFn else { return .unknown }
        switch preflightFn(service, nil) {
        case 0: return .authorized
        case 1: return .denied
        default: return .unknown
        }
    }

    /// Shows the system prompt if the user has not decided yet. Completion runs on the main queue.
    static func request(_ completion: @escaping (Bool) -> Void) {
        guard let requestFn else {
            DispatchQueue.main.async { completion(true) }
            return
        }
        requestFn(service, nil) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }
}
