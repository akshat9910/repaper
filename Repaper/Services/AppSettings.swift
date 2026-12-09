import Foundation
import Observation

/// The user's choices, saved in UserDefaults (the small per-app settings store macOS gives every app).
@MainActor
@Observable
final class AppSettings {
    var source: SourceKind {
        didSet { defaults.set(source.rawValue, forKey: Keys.source) }
    }

    var category: WallpaperCategory {
        didSet { defaults.set(category.rawValue, forKey: Keys.category) }
    }

    /// Unsplash calls this the "Access Key". It is the public half of their key pair and is
    /// sent with every request, so it is kept in plain settings and not in the Keychain.
    var unsplashAccessKey: String {
        didSet { defaults.set(unsplashAccessKey, forKey: Keys.unsplashAccessKey) }
    }

    var hasUnsplashKey: Bool { !unsplashAccessKey.isEmpty }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let key = defaults.string(forKey: Keys.unsplashAccessKey) ?? ""
        let savedSource = defaults.string(forKey: Keys.source).flatMap(SourceKind.init(rawValue:)) ?? .wallhaven
        unsplashAccessKey = key
        // Unsplash cannot work without a key, so never start on it without one.
        source = (savedSource == .unsplash && key.isEmpty) ? .wallhaven : savedSource
        category = defaults.string(forKey: Keys.category).flatMap(WallpaperCategory.init(rawValue:)) ?? .top
    }

    private enum Keys {
        static let source = "source"
        static let category = "category"
        static let unsplashAccessKey = "unsplashAccessKey"
    }
}
