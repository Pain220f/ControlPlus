# Control+

A native macOS menu bar utility for Apple Silicon (macOS 14.2+) that controls:

- **Display brightness** for the built-in panel (same path as Control Center) and external
  monitors over DDC/CI (hardware backlight, not a software overlay)
- **Per-app volume** with mute, using Core Audio process taps (no virtual audio driver)

No third-party dependencies and no network access. It runs as a menu-bar-only agent (`LSUIElement`).

## Build

You only need the Xcode Command Line Tools; full Xcode isn't required.

```bash
scripts/build-app.sh          # -> build/ControlPlus.app (ad-hoc signed)
open build/ControlPlus.app
```

Every build is signed with the Hardened Runtime, which blocks code injection. To sign with a Developer ID instead of ad-hoc:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" scripts/build-app.sh
```

With ad-hoc signing, macOS ties privacy permissions to the exact binary. After a rebuild it
may ask again for System Audio Recording and Accessibility.

To work in Xcode, open `Package.swift`. Xcode treats the package as a project.

## Layout

```
Sources/ControlPlus/
  App/            main, AppDelegate (NSStatusItem + NSPopover), AppState (toggles, SMAppService)
  DisplayEngine/  IOAVService bindings, DDC packet builder, IORegistry display matcher,
                  serial DDC queue, DisplayManager (hotplug), BrightnessKeyTap (CGEventTap)
  AudioEngine/    HAL helpers, process monitor, ProcessTap (tap + private aggregate + IOProc),
                  GainProcessor (real-time smoothed gain), tap manager, permission check, AudioMixer
  UI/             SwiftUI popover, display and app sections, settings/permissions footer
Resources/        Info.plist, entitlements, AppIcon.icns (regenerate: swift scripts/make-icon.swift)
```

## How it works

**Brightness.** The app walks the IORegistry for `DCPAVServiceProxy` entries with
`Location = External` and pairs each one with its `CGDirectDisplayID` by EDID vendor, model and
serial number. A display counts as supported only if it answers a probe read of VCP `0x10`.
Brightness writes go through one serial queue with at least 50 ms between commands. Writes are
coalesced, so a fast slider drag sends only the latest value. The display list is rebuilt
automatically when a monitor is plugged in or removed.

**Brightness keys** are off by default. When you turn them on, the app asks for Accessibility
permission. The keys then change the external display under the cursor. On the built-in
display, the keys keep their normal behavior.

**Per-app volume.** When an app is at 100% and not muted, Control+ doesn't touch its audio at all.
When you move an app's slider away from 100% or mute it, Control+ sets up three things:

- a private tap with `mutedWhenTapped`, covering the app and its helper processes
- a private aggregate device on the current output device
- a real-time IOProc that applies the gain with a smooth ramp, so there are no clicks

Resetting the app to 100% or quitting the app removes all of this. When the default output
device changes, Control+ rebuilds the taps.

**Permissions.** Control+ checks System Audio Recording permission before creating a tap. It
does this because a tap created without permission would silence the app. If the permission is
denied, a status line explains this and links to System Settings.

## Memory

At idle, with the popover closed, the app uses about 13 MB (`footprint`) and 0% CPU. It never
polls. The SwiftUI view tree exists only while the popover is open. Audio processing runs only
for apps whose volume you changed.
