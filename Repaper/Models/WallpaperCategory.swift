import Foundation

/// The kinds of wallpaper the user can pick from the menu at the top of the window.
enum WallpaperCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case top
    case nature
    case mountains
    case ocean
    case space
    case city
    case abstract
    case minimal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .top: "Top picks"
        case .nature: "Nature"
        case .mountains: "Mountains"
        case .ocean: "Ocean"
        case .space: "Space"
        case .city: "City"
        case .abstract: "Abstract"
        case .minimal: "Minimal"
        }
    }

    /// Name of the SF Symbol (Apple's built-in icon set) shown next to the title.
    var symbolName: String {
        switch self {
        case .top: "sparkles"
        case .nature: "leaf"
        case .mountains: "mountain.2"
        case .ocean: "water.waves"
        case .space: "moon.stars"
        case .city: "building.2"
        case .abstract: "circle.hexagongrid"
        case .minimal: "square.dashed"
        }
    }

    /// The word sent to a source's search. `nil` means "no search: use the source's best-of list".
    var searchTerm: String? {
        switch self {
        case .top: nil
        case .nature: "nature"
        case .mountains: "mountains"
        case .ocean: "ocean"
        case .space: "space"
        case .city: "city"
        case .abstract: "abstract"
        case .minimal: "minimalism"
        }
    }
}
