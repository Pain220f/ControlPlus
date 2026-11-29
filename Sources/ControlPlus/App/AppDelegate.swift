import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var state: AppState!

    func applicationDidFinishLaunching(_ notification: Notification) {
        state = AppState()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: "Control+")
            image?.isTemplate = true
            button.image = image
            button.action = #selector(togglePopover(_:))
            button.target = self
        }

        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Tear down taps first so tapped apps are never left muted.
        state?.shutdown()
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        guard let button = statusItem.button else { return }
        // The SwiftUI hierarchy only exists while the popover is open; it is released on close
        // so the idle footprint stays minimal.
        let host = NSHostingController(rootView: PopoverView().environmentObject(state)
            .environmentObject(state.displays)
            .environmentObject(state.audio))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        state.popoverWillOpen()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
    }
}
