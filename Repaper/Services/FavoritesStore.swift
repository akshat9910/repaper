import Foundation
import Observation

/// The list of wallpapers the user marked with a heart. Kept in a small JSON file,
/// so it survives quitting the app.
@MainActor
@Observable
final class FavoritesStore {
    /// Newest first.
    private(set) var wallpapers: [Wallpaper] = []

    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Wallpaper].self, from: data) {
            wallpapers = saved
        }
    }

    func contains(_ wallpaper: Wallpaper) -> Bool {
        wallpapers.contains { $0.id == wallpaper.id }
    }

    func toggle(_ wallpaper: Wallpaper) {
        if contains(wallpaper) {
            remove(wallpaper)
        } else {
            wallpapers.insert(wallpaper, at: 0)
            save()
        }
    }

    func remove(_ wallpaper: Wallpaper) {
        wallpapers.removeAll { $0.id == wallpaper.id }
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(wallpapers)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Repaper: could not save favorites: \(error.localizedDescription)")
        }
    }
}
