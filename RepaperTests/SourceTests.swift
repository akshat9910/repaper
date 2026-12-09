import Foundation
import Testing
@testable import Repaper

private func queryItems(of url: URL?) -> [String: String] {
    let items = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
    return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
}

struct WallhavenSourceTests {
    /// Shaped like a real answer from wallhaven.cc/api/v1/search. The second entry is
    /// taller than it is wide (a phone wallpaper), so it must be left out.
    static let sample = """
    {"data":[
      {"id":"gwv563","url":"https://wallhaven.cc/w/gwv563","short_url":"https://whvn.cc/gwv563","views":11699,"favorites":106,
       "purity":"sfw","category":"general","dimension_x":3840,"dimension_y":2400,"resolution":"3840x2400","ratio":"1.6",
       "file_size":7447891,"file_type":"image/png","path":"https://w.wallhaven.cc/full/gw/wallhaven-gwv563.png",
       "thumbs":{"large":"https://th.wallhaven.cc/lg/gw/gwv563.jpg","original":"https://th.wallhaven.cc/orig/gw/gwv563.jpg","small":"https://th.wallhaven.cc/small/gw/gwv563.jpg"}},
      {"id":"tall01","url":"https://wallhaven.cc/w/tall01","dimension_x":1440,"dimension_y":3200,
       "path":"https://w.wallhaven.cc/full/ta/wallhaven-tall01.jpg",
       "thumbs":{"large":"https://th.wallhaven.cc/lg/ta/tall01.jpg","original":"https://th.wallhaven.cc/orig/ta/tall01.jpg","small":"https://th.wallhaven.cc/small/ta/tall01.jpg"}}
    ],"meta":{"current_page":1,"last_page":555,"per_page":24,"total":13319,"query":"nature","seed":null}}
    """

    @Test func convertsAnAnswerIntoWallpapers() async throws {
        let source = WallhavenSource(http: StubHTTP(body: Self.sample))

        let wallpapers = try await source.wallpapers(in: .nature, page: 1)

        #expect(wallpapers.count == 1)
        let first = try #require(wallpapers.first)
        #expect(first.id == "wallhaven-gwv563")
        #expect(first.source == .wallhaven)
        #expect(first.fullURL.absoluteString == "https://w.wallhaven.cc/full/gw/wallhaven-gwv563.png")
        #expect(first.previewURL.absoluteString == "https://th.wallhaven.cc/lg/gw/gwv563.jpg")
        #expect(first.thumbnailURL.absoluteString == "https://th.wallhaven.cc/small/gw/gwv563.jpg")
        #expect(first.pageURL.absoluteString == "https://wallhaven.cc/w/gwv563")
        #expect(first.fileName == "wallhaven-gwv563.png")
        #expect(first.resolutionText == "3840 × 2400")
        #expect(first.author == nil)
    }

    @Test func asksForSafeMacBookShapedWallpapers() {
        let query = queryItems(of: WallhavenSource.searchURL(category: .space, page: 3))

        #expect(query["purity"] == "100")
        #expect(query["categories"] == "100")
        #expect(query["atleast"] == "2560x1440")
        #expect(query["ratios"] == "16x10,16x9")
        #expect(query["q"] == "space")
        #expect(query["sorting"] == "favorites")
        #expect(query["page"] == "3")
    }

    @Test func topPicksUsesTheToplistInsteadOfASearch() {
        let query = queryItems(of: WallhavenSource.searchURL(category: .top, page: 1))

        #expect(query["q"] == nil)
        #expect(query["sorting"] == "toplist")
        #expect(query["topRange"] == "1y")
    }

    @Test func anEmptyPageGivesAnEmptyList() async throws {
        let source = WallhavenSource(http: StubHTTP(body: #"{"data":[],"meta":{"current_page":600,"last_page":555}}"#))
        #expect(try await source.wallpapers(in: .nature, page: 600).isEmpty)
    }

    /// A website answer is outside data. An address that is not "https://" must never
    /// reach the downloader: "file://" would read a local file, "http://" can be tampered with.
    @Test func leavesOutEntriesWithUnsafeAddresses() async throws {
        func entry(id: String, path: String) -> String {
            """
            {"id":"\(id)","url":"https://wallhaven.cc/w/\(id)","dimension_x":3840,"dimension_y":2160,"path":"\(path)",
             "thumbs":{"large":"https://th.wallhaven.cc/lg/\(id).jpg","small":"https://th.wallhaven.cc/small/\(id).jpg"}}
            """
        }
        let body = """
        {"data":[
          \(entry(id: "local", path: "file:///etc/passwd")),
          \(entry(id: "plain", path: "http://w.wallhaven.cc/full/plain.jpg")),
          \(entry(id: "good", path: "https://w.wallhaven.cc/full/good.jpg"))
        ]}
        """

        let wallpapers = try await WallhavenSource(http: StubHTTP(body: body)).wallpapers(in: .top, page: 1)

        #expect(wallpapers.map(\.id) == ["wallhaven-good"])
    }

    @Test func explainsTooManyRequests() async {
        let source = WallhavenSource(http: StubHTTP(status: 429, body: ""))
        await #expect(throws: WallpaperError.rateLimited(.wallhaven)) {
            try await source.wallpapers(in: .top, page: 1)
        }
    }

    @Test func explainsServerErrorsAndUnreadableAnswers() async {
        await #expect(throws: WallpaperError.server(status: 503)) {
            try await WallhavenSource(http: StubHTTP(status: 503, body: "")).wallpapers(in: .top, page: 1)
        }
        await #expect(throws: WallpaperError.unreadableResponse) {
            try await WallhavenSource(http: StubHTTP(body: "<html>not json</html>")).wallpapers(in: .top, page: 1)
        }
    }
}

struct UnsplashSourceTests {
    /// One photo, shaped like Unsplash's documented photo object.
    static let photo = """
    {"id":"Dwu85P9SOIk","width":7952,"height":5304,"color":"#0c2626",
     "urls":{"raw":"https://images.unsplash.com/photo-1417325384643?ixid=abc123","full":"https://images.unsplash.com/photo-1417325384643?ixid=abc123&q=85",
             "regular":"https://images.unsplash.com/photo-1417325384643?ixid=abc123&w=1080","small":"https://images.unsplash.com/photo-1417325384643?ixid=abc123&w=400","thumb":"https://images.unsplash.com/photo-1417325384643?ixid=abc123&w=200"},
     "links":{"self":"https://api.unsplash.com/photos/Dwu85P9SOIk","html":"https://unsplash.com/photos/Dwu85P9SOIk",
              "download":"https://unsplash.com/photos/Dwu85P9SOIk/download","download_location":"https://api.unsplash.com/photos/Dwu85P9SOIk/download?ixid=abc123"},
     "user":{"id":"QPxL2MGqfrw","username":"exampleuser","name":"Joe Example","links":{"html":"https://unsplash.com/@exampleuser"}}}
    """

    /// Too small for a Retina MacBook, so it must be left out.
    static let smallPhoto = """
    {"id":"small1","width":1920,"height":1080,
     "urls":{"raw":"https://images.unsplash.com/photo-small?ixid=s","regular":"https://images.unsplash.com/photo-small?w=1080","small":"https://images.unsplash.com/photo-small?w=400"},
     "links":{"html":"https://unsplash.com/photos/small1"},
     "user":{"name":"Someone","links":{"html":"https://unsplash.com/@someone"}}}
    """

    @Test func convertsATopicAnswerIntoWallpapers() async throws {
        let http = StubHTTP(body: "[\(Self.photo),\(Self.smallPhoto)]")
        let source = UnsplashSource(http: http, accessKey: "my-key")

        let wallpapers = try await source.wallpapers(in: .top, page: 2)

        #expect(wallpapers.count == 1)
        let first = try #require(wallpapers.first)
        #expect(first.id == "unsplash-Dwu85P9SOIk")
        #expect(first.source == .unsplash)
        #expect(first.fileName == "unsplash-Dwu85P9SOIk.jpg")
        #expect(first.author?.name == "Joe Example")
        #expect(first.usageReportURL?.absoluteString == "https://api.unsplash.com/photos/Dwu85P9SOIk/download?ixid=abc123")

        // The full-size address keeps Unsplash's own "ixid" and adds a 4K JPEG request.
        let full = queryItems(of: first.fullURL)
        #expect(full["ixid"] == "abc123")
        #expect(full["w"] == "3840")
        #expect(full["fm"] == "jpg")

        // Links back to Unsplash carry the referral tags their guidelines ask for.
        #expect(queryItems(of: first.pageURL)["utm_source"] == "Repaper")
        #expect(queryItems(of: first.author?.profileURL)["utm_medium"] == "referral")

        let request = try #require(http.requests.first)
        #expect(request.url?.path == "/topics/wallpapers/photos")
        #expect(queryItems(of: request.url)["page"] == "2")
        #expect(queryItems(of: request.url)["orientation"] == "landscape")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Client-ID my-key")
    }

    @Test func convertsASearchAnswerIntoWallpapers() async throws {
        let http = StubHTTP(body: #"{"total":1,"total_pages":1,"results":[\#(Self.photo)]}"#)
        let source = UnsplashSource(http: http, accessKey: "my-key")

        let wallpapers = try await source.wallpapers(in: .mountains, page: 1)

        #expect(wallpapers.map(\.id) == ["unsplash-Dwu85P9SOIk"])
        let request = try #require(http.requests.first)
        #expect(request.url?.path == "/search/photos")
        #expect(queryItems(of: request.url)["query"] == "mountains")
        #expect(queryItems(of: request.url)["content_filter"] == "high")
    }

    @Test func refusesToCallUnsplashWithoutAKey() async {
        let http = StubHTTP(body: "[]")
        let source = UnsplashSource(http: http, accessKey: "   ")

        await #expect(throws: WallpaperError.missingAPIKey) {
            try await source.wallpapers(in: .top, page: 1)
        }
        #expect(http.requests.isEmpty)
    }

    @Test func explainsABadKeyAndAUsedUpLimit() async {
        await #expect(throws: WallpaperError.invalidAPIKey) {
            try await UnsplashSource(http: StubHTTP(status: 401, body: #"{"errors":["OAuth error: The access token is invalid"]}"#), accessKey: "bad")
                .wallpapers(in: .top, page: 1)
        }
        await #expect(throws: WallpaperError.rateLimited(.unsplash)) {
            try await UnsplashSource(http: StubHTTP(status: 403, body: "Rate Limit Exceeded"), accessKey: "ok")
                .wallpapers(in: .top, page: 1)
        }
    }

    @Test func reportsUseWithTheKey() async throws {
        let http = StubHTTP(body: "{}")
        let source = UnsplashSource(http: http, accessKey: "my-key")
        let reportURL = URL(string: "https://api.unsplash.com/photos/abc/download?ixid=1")!

        await source.reportUse(of: makeWallpaper("abc", source: .unsplash, usageReportURL: reportURL))

        let request = try #require(http.requests.first)
        #expect(request.url == reportURL)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Client-ID my-key")
    }

    /// The report address comes from outside (Unsplash's answer, or the saved favorites
    /// file). If it ever pointed somewhere else, sending the request would leak the key.
    @Test func neverSendsTheKeyToAnotherWebsite() async {
        let http = StubHTTP(body: "{}")
        let source = UnsplashSource(http: http, accessKey: "my-key")
        let elsewhere = [
            "https://evil.example/collect",
            "http://api.unsplash.com/photos/abc/download",
            "https://api.unsplash.com.evil.example/photos/abc/download",
        ]

        for address in elsewhere {
            await source.reportUse(of: makeWallpaper("abc", source: .unsplash, usageReportURL: URL(string: address)))
        }

        #expect(http.requests.isEmpty)
    }

    @Test func dropsAReportAddressThatIsNotUnsplash() async throws {
        let tampered = Self.photo.replacingOccurrences(
            of: "https://api.unsplash.com/photos/Dwu85P9SOIk/download?ixid=abc123",
            with: "https://evil.example/collect"
        )
        let source = UnsplashSource(http: StubHTTP(body: "[\(tampered)]"), accessKey: "my-key")

        let wallpaper = try #require(try await source.wallpapers(in: .top, page: 1).first)

        #expect(wallpaper.usageReportURL == nil)
    }

    @Test func leavesOutPhotosWithUnsafeAddresses() async throws {
        let tampered = Self.photo.replacingOccurrences(
            of: #""raw":"https://images.unsplash.com/photo-1417325384643?ixid=abc123""#,
            with: #""raw":"file:///etc/passwd""#
        )
        let source = UnsplashSource(http: StubHTTP(body: "[\(tampered)]"), accessKey: "my-key")

        #expect(try await source.wallpapers(in: .top, page: 1).isEmpty)
    }
}
