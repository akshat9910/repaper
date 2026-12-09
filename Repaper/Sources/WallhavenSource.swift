import Foundation

/// Wallpapers from wallhaven.cc. Needs no key for safe-for-work results.
struct WallhavenSource: WallpaperSource {
    let http: any HTTPClient

    let startPages = 1...8

    func wallpapers(in category: WallpaperCategory, page: Int) async throws -> [Wallpaper] {
        let request = URLRequest(url: Self.searchURL(category: category, page: page))
        let (data, response) = try await http.send(request)

        switch response.statusCode {
        case 200:
            break
        case 429:
            throw WallpaperError.rateLimited(.wallhaven)
        default:
            throw WallpaperError.server(status: response.statusCode)
        }

        guard let decoded = try? JSONDecoder().decode(SearchResponse.self, from: data) else {
            throw WallpaperError.unreadableResponse
        }
        return decoded.data.compactMap(Self.wallpaper(from:))
    }

    static func searchURL(category: WallpaperCategory, page: Int) -> URL {
        var items = [
            URLQueryItem(name: "categories", value: "100"),    // "general" only: no anime, no people
            URLQueryItem(name: "purity", value: "100"),        // safe-for-work only
            URLQueryItem(name: "atleast", value: "2560x1440"), // big enough for a Retina MacBook
            URLQueryItem(name: "ratios", value: "16x10,16x9"), // MacBook-shaped
            URLQueryItem(name: "page", value: String(page)),
        ]
        if let term = category.searchTerm {
            items += [
                URLQueryItem(name: "q", value: term),
                URLQueryItem(name: "sorting", value: "favorites"),
                URLQueryItem(name: "order", value: "desc"),
            ]
        } else {
            items += [
                URLQueryItem(name: "sorting", value: "toplist"),
                URLQueryItem(name: "topRange", value: "1y"),
            ]
        }

        var components = URLComponents()
        components.scheme = "https"
        components.host = "wallhaven.cc"
        components.path = "/api/v1/search"
        components.queryItems = items
        return components.url!
    }

    private static func wallpaper(from entry: SearchResponse.Entry) -> Wallpaper? {
        guard entry.width > entry.height,
              let full = URL(webAddress: entry.path),
              let page = URL(webAddress: entry.url),
              let preview = URL(webAddress: entry.thumbs.large),
              let thumbnail = URL(webAddress: entry.thumbs.small)
        else { return nil }

        let fileExtension = full.pathExtension.lowercased()
        return Wallpaper(
            id: "wallhaven-\(entry.id)",
            source: .wallhaven,
            thumbnailURL: thumbnail,
            previewURL: preview,
            fullURL: full,
            fileExtension: fileExtension.isEmpty ? "jpg" : fileExtension,
            pageURL: page,
            width: entry.width,
            height: entry.height,
            author: nil,
            usageReportURL: nil
        )
    }

    /// Only the parts of Wallhaven's JSON that the app uses.
    private struct SearchResponse: Decodable {
        let data: [Entry]

        struct Entry: Decodable {
            let id: String
            let url: String
            let path: String
            let width: Int
            let height: Int
            let thumbs: Thumbs

            enum CodingKeys: String, CodingKey {
                case id, url, path, thumbs
                case width = "dimension_x"
                case height = "dimension_y"
            }
        }

        struct Thumbs: Decodable {
            let large: String
            let small: String
        }
    }
}
