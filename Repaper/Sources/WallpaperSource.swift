import Foundation

/// A website the app can get wallpapers from. Each source turns its own JSON
/// into the shared `Wallpaper` type, so the rest of the app never cares which
/// site a wallpaper came from.
protocol WallpaperSource: Sendable {
    /// A fresh browsing session starts on a random page in this range, so the
    /// user does not see the same wallpapers first every time.
    var startPages: ClosedRange<Int> { get }

    /// One page of wallpapers. An empty array means "there is no such page".
    func wallpapers(in category: WallpaperCategory, page: Int) async throws -> [Wallpaper]

    /// Tells the source that a wallpaper was really used (applied or saved).
    func reportUse(of wallpaper: Wallpaper) async
}

extension WallpaperSource {
    func reportUse(of wallpaper: Wallpaper) async {}
}
