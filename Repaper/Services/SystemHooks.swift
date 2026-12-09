import AppKit
import ServiceManagement

/// Reads and changes the desktop picture. Behind a protocol so tests can check the logic
/// without really changing the wallpaper of the Mac running the tests.
///
/// Important limit: macOS only lets an app touch the Space (virtual desktop) that is in
/// front on each screen. There is no way to reach the other Spaces from here.
@MainActor
protocol DesktopWallpaperSetting {
    /// What each screen is showing right now, on the Space in front. One entry per screen.
    /// `nil` means macOS did not say.
    func currentWallpapers() -> [URL?]

    /// Shows `file` on every screen, on the Space in front.
    func setWallpaper(to file: URL) throws

    /// True when a full-screen app is in front. Its Space has no visible desktop, so a
    /// wallpaper set right now cannot be seen until the user goes to a normal desktop.
    var isFullScreenAppInFront: Bool { get }
}

struct SystemDesktopWallpaper: DesktopWallpaperSetting {
    func currentWallpapers() -> [URL?] {
        NSScreen.screens.map { NSWorkspace.shared.desktopImageURL(for: $0) }
    }

    func setWallpaper(to file: URL) throws {
        // Fill the whole screen, cropping the edges if the picture's shape differs.
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true,
        ]
        for screen in NSScreen.screens {
            // Leave a screen alone if it already shows this file, so it does not flicker.
            let current = NSWorkspace.shared.desktopImageURL(for: screen)
            if current?.standardizedFileURL.path == file.standardizedFileURL.path { continue }
            try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: options)
        }
    }

    var isFullScreenAppInFront: Bool {
        // Look at the windows on screen right now. A normal window that covers a whole
        // display, menu bar area included, is a full-screen app.
        let listing = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        let windows = listing as? [[String: Any]] ?? []
        let displays = NSScreen.screens.compactMap { screen -> CGRect? in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            return number.map(CGDisplayBounds)
        }
        return windows.contains { window in
            guard (window[kCGWindowLayer as String] as? Int) == 0,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let box = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: box)
            else { return false }
            return displays.contains(bounds)
        }
    }
}

/// Turns "open at login" on and off.
@MainActor
protocol LoginItemControlling {
    var isEnabled: Bool { get }
    func setEnabled(_ enabled: Bool) throws
}

struct SystemLoginItem: LoginItemControlling {
    var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
