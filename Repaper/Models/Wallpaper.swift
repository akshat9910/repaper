import Foundation

/// Which website a wallpaper came from.
enum SourceKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case wallhaven
    case unsplash

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .wallhaven: "Wallhaven"
        case .unsplash: "Unsplash"
        }
    }
}

/// One wallpaper, in a single shape that every source is converted into.
struct Wallpaper: Identifiable, Codable, Hashable, Sendable {
    struct Author: Codable, Hashable, Sendable {
        let name: String
        let profileURL: URL?
    }

    /// Unique across sources, for example "wallhaven-gwv563". Also the file name on disk.
    let id: String
    let source: SourceKind
    /// Tiny image for the favorites grid.
    let thumbnailURL: URL
    /// Small image shown first in the viewer, while the full file is still downloading.
    let previewURL: URL
    /// The full-size file that gets applied or saved.
    let fullURL: URL
    /// File extension of the full-size file, without the dot.
    let fileExtension: String
    /// The wallpaper's page on the source website.
    let pageURL: URL
    let width: Int
    let height: Int
    let author: Author?
    /// Unsplash asks apps to call this address each time a photo is really used.
    let usageReportURL: URL?

    /// Name of the full-size file on disk.
    ///
    /// The id and extension come from a website, so they are cleaned first. Without this,
    /// an id such as "../../Documents/notes" would point outside the app's own folders,
    /// and the app could overwrite or delete a file there.
    var fileName: String {
        "\(Self.safeForFileName(id)).\(Self.safeForFileName(fileExtension))"
    }

    var resolutionText: String { "\(width) × \(height)" }

    /// Keeps plain letters, digits, "-" and "_". Everything else becomes "_".
    private static func safeForFileName(_ text: String) -> String {
        let cleaned = text.prefix(80).map { character -> Character in
            let isPlain = character.isASCII && (character.isLetter || character.isNumber)
            return isPlain || character == "-" || character == "_" ? character : "_"
        }
        return cleaned.isEmpty ? "_" : String(cleaned)
    }
}

extension URL {
    /// Turns text from a website into a URL, but only for a normal "https://" address.
    /// This keeps out things like "file:///..." (which would read a local file) and
    /// plain "http://" (which anyone on the same network could tamper with).
    init?(webAddress: String) {
        guard let url = URL(string: webAddress),
              url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false
        else { return nil }
        self = url
    }
}
