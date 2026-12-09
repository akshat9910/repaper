import Foundation
import os

/// Keeps the wallpaper the user picked on every Space (virtual desktop).
///
/// Why this exists: macOS only lets an app change the Space that is in front. So one
/// call can never update all Spaces. Instead, the keeper remembers the chosen file and
/// puts it on each Space when the user arrives there.
///
/// It also has to know when to stop. If the user picks a different wallpaper somewhere
/// else, for example in System Settings, the keeper must not fight that choice. It
/// notices because the Space in front stops showing its file, and then it stands down
/// until the next "Set as wallpaper".
@MainActor
final class WallpaperKeeper {
    /// The file being kept on every Space. `nil` means the keeper is standing down.
    private(set) var file: URL?

    private let desktop: any DesktopWallpaperSetting
    private let defaults: UserDefaults
    private let now: () -> Date
    private let log: Logger
    /// How many checks in a row found a different wallpaper on the Space in front.
    private var mismatchesInARow = 0
    /// Until this moment, `check` does not judge what it sees. See `settlingTime`.
    private var quietUntil = Date.distantPast

    private static let savedPathKey = "keptWallpaperPath"

    /// macOS applies a wallpaper change a little later than it is asked to: about two
    /// seconds was measured while a Space was sliding in. For that long, the screen still
    /// reports the old picture. Judging during that gap would look exactly like "the user
    /// changed it somewhere else", so the keeper waits this long after its own changes.
    static let settlingTime: TimeInterval = 10

    init(desktop: any DesktopWallpaperSetting, defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.desktop = desktop
        self.defaults = defaults
        self.now = now
        // Tests use a pretend desktop. Their lines would only confuse someone reading the real log.
        self.log = AppEnvironment.isRunningTests
            ? Logger(.disabled)
            : Logger(subsystem: "io.github.akshat9910.Repaper", category: "keeper")
    }

    /// Called once when the app starts. Carries on from before the app was closed, but
    /// only if this Space still shows our file. If it shows something else, the user may
    /// have changed it while the app was closed, and overriding that would be rude.
    func resumeIfPossible() {
        guard file == nil, let path = defaults.string(forKey: Self.savedPathKey) else { return }
        let saved = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path), !isSomethingElseShowing(than: saved) {
            file = saved
            log.notice("resuming with \(saved.lastPathComponent, privacy: .public)")
        } else {
            defaults.removeObject(forKey: Self.savedPathKey)
        }
    }

    var isFullScreenAppInFront: Bool {
        desktop.isFullScreenAppInFront
    }

    /// The user pressed "Set as wallpaper".
    func keep(_ newFile: URL) throws {
        try desktop.setWallpaper(to: newFile)
        file = newFile
        mismatchesInARow = 0
        quietUntil = now().addingTimeInterval(Self.settlingTime)
        defaults.set(newFile.path, forKey: Self.savedPathKey)
        log.notice("set \(newFile.lastPathComponent, privacy: .public), full-screen app in front: \(self.desktop.isFullScreenAppInFront)")
    }

    /// A different Space came to the front, or a screen was plugged in or out.
    func spaceChanged() {
        guard let file else { return }
        mismatchesInARow = 0
        guard needsWallpaper(file) else { return }
        do {
            try desktop.setWallpaper(to: file)
            quietUntil = now().addingTimeInterval(Self.settlingTime)
            log.notice("arrived on a Space without the wallpaper, set \(file.lastPathComponent, privacy: .public)")
        } catch {
            log.error("could not set the wallpaper on this Space: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Called every few seconds. If the Space in front keeps showing something else,
    /// the user changed the wallpaper another way, so stop.
    ///
    /// It waits for two checks in a row. One odd reading can simply be a Space switch
    /// that `spaceChanged` has not been told about yet.
    func check() {
        guard let file else { return }
        guard now() >= quietUntil, isSomethingElseShowing(than: file) else {
            mismatchesInARow = 0
            return
        }
        mismatchesInARow += 1
        if mismatchesInARow >= 2 {
            log.notice("the wallpaper was changed somewhere else, standing down")
            self.file = nil
            mismatchesInARow = 0
            defaults.removeObject(forKey: Self.savedPathKey)
        }
    }

    // MARK: - Comparing

    /// True if any screen is not showing `file`. Used when arriving on a Space: an
    /// unknown answer (`nil`) counts as "needs it", because setting again is harmless.
    private func needsWallpaper(_ file: URL) -> Bool {
        desktop.currentWallpapers().contains { $0.map { !Self.isSame($0, file) } ?? true }
    }

    /// True if any screen is definitely showing a different file. Used before giving up:
    /// an unknown answer (`nil`) does not count, because giving up needs real evidence.
    private func isSomethingElseShowing(than file: URL) -> Bool {
        desktop.currentWallpapers().contains { $0.map { !Self.isSame($0, file) } ?? false }
    }

    private static func isSame(_ first: URL, _ second: URL) -> Bool {
        first.standardizedFileURL.path == second.standardizedFileURL.path
    }
}
