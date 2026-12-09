import Foundation

/// Photos from unsplash.com. Needs a free access key from unsplash.com/developers.
struct UnsplashSource: WallpaperSource {
    /// Unsplash asks apps to add this to every link back to their site.
    static let referral = [
        URLQueryItem(name: "utm_source", value: "Repaper"),
        URLQueryItem(name: "utm_medium", value: "referral"),
    ]

    let http: any HTTPClient
    let accessKey: String

    let startPages = 1...5

    func wallpapers(in category: WallpaperCategory, page: Int) async throws -> [Wallpaper] {
        let request = try authorized(Self.listURL(category: category, page: page))
        let (data, response) = try await http.send(request)

        switch response.statusCode {
        case 200:
            break
        case 401:
            throw WallpaperError.invalidAPIKey
        case 403, 429:
            // Unsplash answers 403 once the hourly request limit is used up.
            throw WallpaperError.rateLimited(.unsplash)
        default:
            throw WallpaperError.server(status: response.statusCode)
        }

        // The two endpoints answer in different shapes:
        // a topic gives a bare list, a search wraps the list in { "results": [...] }.
        let decoder = JSONDecoder()
        let photos: [Photo]
        if category.searchTerm == nil {
            guard let list = try? decoder.decode([Photo].self, from: data) else {
                throw WallpaperError.unreadableResponse
            }
            photos = list
        } else {
            guard let search = try? decoder.decode(SearchResponse.self, from: data) else {
                throw WallpaperError.unreadableResponse
            }
            photos = search.results
        }
        return photos.compactMap(Self.wallpaper(from:))
    }

    func reportUse(of wallpaper: Wallpaper) async {
        guard let url = wallpaper.usageReportURL, Self.isUnsplashAPI(url),
              let request = try? authorized(url)
        else { return }
        _ = try? await http.send(request)
    }

    /// The access key must only ever be sent to Unsplash's own API. The report address
    /// arrives inside Unsplash's answer, so it is checked instead of trusted: a wrong
    /// address there would otherwise hand the key to some other website.
    static func isUnsplashAPI(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.lowercased() == "api.unsplash.com"
    }

    static func listURL(category: WallpaperCategory, page: Int) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.unsplash.com"
        var items = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "per_page", value: "30"),
            URLQueryItem(name: "orientation", value: "landscape"),
        ]
        if let term = category.searchTerm {
            components.path = "/search/photos"
            items += [
                URLQueryItem(name: "query", value: term),
                URLQueryItem(name: "content_filter", value: "high"),
            ]
        } else {
            components.path = "/topics/wallpapers/photos"
        }
        components.queryItems = items
        return components.url!
    }

    private func authorized(_ url: URL) throws -> URLRequest {
        let key = accessKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw WallpaperError.missingAPIKey }
        var request = URLRequest(url: url)
        request.setValue("Client-ID \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("v1", forHTTPHeaderField: "Accept-Version")
        return request
    }

    private static func wallpaper(from photo: Photo) -> Wallpaper? {
        guard photo.width > photo.height, photo.width >= 2560,
              let full = adding(sizing, to: photo.urls.raw),
              let preview = URL(webAddress: photo.urls.regular),
              let thumbnail = URL(webAddress: photo.urls.small),
              let page = adding(referral, to: photo.links.html)
        else { return nil }

        return Wallpaper(
            id: "unsplash-\(photo.id)",
            source: .unsplash,
            thumbnailURL: thumbnail,
            previewURL: preview,
            fullURL: full,
            fileExtension: "jpg",
            pageURL: page,
            width: photo.width,
            height: photo.height,
            author: Wallpaper.Author(name: photo.user.name, profileURL: adding(referral, to: photo.user.links.html)),
            usageReportURL: photo.links.downloadLocation
                .flatMap(URL.init(webAddress:))
                .flatMap { isUnsplashAPI($0) ? $0 : nil }
        )
    }

    /// Asks Unsplash's image server for a 4K-wide JPEG instead of the huge original.
    private static let sizing = [
        URLQueryItem(name: "w", value: "3840"),
        URLQueryItem(name: "q", value: "85"),
        URLQueryItem(name: "fm", value: "jpg"),
        URLQueryItem(name: "fit", value: "max"),
    ]

    private static func adding(_ extra: [URLQueryItem], to address: String) -> URL? {
        guard let url = URL(webAddress: address),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        components.queryItems = (components.queryItems ?? []) + extra
        return components.url
    }

    /// Only the parts of Unsplash's JSON that the app uses.
    private struct SearchResponse: Decodable {
        let results: [Photo]
    }

    private struct Photo: Decodable {
        let id: String
        let width: Int
        let height: Int
        let urls: Addresses
        let links: Links
        let user: User

        struct Addresses: Decodable {
            let raw: String
            let regular: String
            let small: String
        }

        struct Links: Decodable {
            let html: String
            let downloadLocation: String?

            enum CodingKeys: String, CodingKey {
                case html
                case downloadLocation = "download_location"
            }
        }

        struct User: Decodable {
            let name: String
            let links: ProfileLinks
        }

        struct ProfileLinks: Decodable {
            let html: String
        }
    }
}
