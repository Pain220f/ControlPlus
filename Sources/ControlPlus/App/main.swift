import AppKit

// Menu-bar-only agent: LSUIElement = YES in Info.plist, accessory policy here as a fallback
// when the binary is run directly (e.g. `swift run`).
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
