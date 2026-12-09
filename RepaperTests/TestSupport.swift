import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
@testable import Repaper

// MARK: - Sample data

func makeWallpaper(_ name: String, source: SourceKind = .wallhaven, usageReportURL: URL? = nil) -> Wallpaper {
    Wallpaper(
        id: "\(source.rawValue)-\(name)",
        source: source,
        thumbnailURL: URL(string: "https://example.test/thumb/\(name).jpg")!,
        previewURL: URL(string: "https://example.test/preview/\(name).jpg")!,
        fullURL: URL(string: "https://example.test/full/\(name).png")!,
        fileExtension: "png",
        pageURL: URL(string: "https://example.test/page/\(name)")!,
        width: 3840,
        height: 2400,
        author: source == .unsplash ? Wallpaper.Author(name: "Sample Person", profileURL: URL(string: "https://example.test/person")) : nil,
        usageReportURL: usageReportURL
    )
}

func makeTemporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: "RepaperTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

/// A picture with a diagonal colour fade, so screenshots show something that looks like a wallpaper.
func makeTestImage(width: Int = 64, height: Int = 40) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let colors = [
        CGColor(red: 0.10, green: 0.16, blue: 0.42, alpha: 1),
        CGColor(red: 0.72, green: 0.30, blue: 0.52, alpha: 1),
        CGColor(red: 0.98, green: 0.72, blue: 0.40, alpha: 1),
    ] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1])!
    context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
    return context.makeImage()!
}

func makePNG(width: Int = 64, height: Int = 40) -> Data {
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, makeTestImage(width: width, height: height), nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

// MARK: - Fakes

/// Answers HTTP requests from a closure and remembers every request it was given.
final class StubHTTP: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    private let respond: @Sendable (URLRequest) throws -> (status: Int, body: Data)

    init(respond: @escaping @Sendable (URLRequest) throws -> (status: Int, body: Data)) {
        self.respond = respond
    }

    convenience init(status: Int = 200, body: String) {
        self.init { _ in (status, Data(body.utf8)) }
    }

    var requests: [URLRequest] {
        lock.withLock { recorded }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { recorded.append(request) }
        let answer = try respond(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!
        return (answer.body, response)
    }
}

/// A wallpaper source that serves pages from a dictionary.
actor FakeSource: WallpaperSource {
    nonisolated let startPages: ClosedRange<Int>

    private var pages: [Int: [Wallpaper]]
    private var failure: (any Error)?
    private(set) var requestedPages: [Int] = []
    private(set) var requestedCategories: [WallpaperCategory] = []
    private(set) var reported: [Wallpaper] = []

    init(pages: [Int: [Wallpaper]] = [:], startPages: ClosedRange<Int> = 1...1) {
        self.pages = pages
        self.startPages = startPages
    }

    func fail(with error: (any Error)?) {
        failure = error
    }

    func wallpapers(in category: WallpaperCategory, page: Int) async throws -> [Wallpaper] {
        requestedPages.append(page)
        requestedCategories.append(category)
        if let failure { throw failure }
        return pages[page] ?? []
    }

    func reportUse(of wallpaper: Wallpaper) async {
        reported.append(wallpaper)
    }
}

struct FakePreviews: PreviewLoading {
    var failingURLs: Set<URL> = []

    func image(at url: URL, maxPixelSize: Int) async throws -> CGImage {
        if failingURLs.contains(url) { throw WallpaperError.notAnImage }
        return makeTestImage(width: 712, height: 444)
    }

    func image(fromFile file: URL, maxPixelSize: Int) async throws -> CGImage {
        makeTestImage(width: 712, height: 444)
    }
}

/// Pretends to download: writes a tiny real PNG where the file was asked to go.
actor FakeDownloader: FileDownloading {
    private(set) var fetchedURLs: [URL] = []
    private var failure: (any Error)?
    private var body: Data

    init(body: Data = makePNG()) {
        self.body = body
    }

    func fail(with error: (any Error)?) {
        failure = error
    }

    func fetchFile(from url: URL, to destination: URL) async throws {
        fetchedURLs.append(url)
        if let failure { throw failure }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try body.write(to: destination)
    }
}

/// A pretend desktop. Tests imitate "the user switched to another Space" by changing `showing`.
@MainActor
final class FakeDesktop: DesktopWallpaperSetting {
    static let aerial = URL(fileURLWithPath: "/System/Library/CoreServices/DefaultDesktop.heic")

    /// What each pretend screen shows on the Space in front.
    var showing: [URL?] = [FakeDesktop.aerial]
    var appliedFiles: [URL] = []
    var failure: (any Error)?
    var isFullScreenAppInFront = false

    func currentWallpapers() -> [URL?] {
        showing
    }

    func setWallpaper(to file: URL) throws {
        if let failure { throw failure }
        appliedFiles.append(file)
        showing = showing.map { _ in file }
    }
}

@MainActor
final class FakeLoginItem: LoginItemControlling {
    var isEnabled = false
    var failure: (any Error)?

    func setEnabled(_ enabled: Bool) throws {
        if let failure { throw failure }
        isEnabled = enabled
    }
}

// MARK: - A model wired to fakes

/// Everything a model test needs: the model, plus handles on the fakes behind it.
@MainActor
struct Harness {
    let model: BrowserModel
    let wallhaven: FakeSource
    let unsplash: FakeSource
    let downloader = FakeDownloader()
    let desktop = FakeDesktop()
    let loginItem = FakeLoginItem()
    let root: URL
    let library: ImageLibrary
    let keeper: WallpaperKeeper

    init(
        pages: [Int: [Wallpaper]] = [:],
        unsplashPages: [Int: [Wallpaper]] = [:],
        startPages: ClosedRange<Int> = 1...1,
        startPage: Int = 1,
        previews: FakePreviews = FakePreviews(),
        windowOpen: Bool = true,
        configure: (AppSettings) -> Void = { _ in }
    ) throws {
        let root = try makeTemporaryDirectory()
        let wallhaven = FakeSource(pages: pages, startPages: startPages)
        let unsplash = FakeSource(pages: unsplashPages)
        let library = ImageLibrary(
            cacheDirectory: root.appending(path: "cache"),
            desktopDirectory: root.appending(path: "desktop"),
            downloadsDirectory: root.appending(path: "downloads"),
            downloader: downloader
        )

        let suite = "RepaperTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let settings = AppSettings(defaults: defaults)
        configure(settings)
        let keeper = WallpaperKeeper(desktop: desktop, defaults: defaults)

        let dependencies = BrowserModel.Dependencies(
            makeSource: { kind, _ in kind == .wallhaven ? wallhaven : unsplash },
            library: library,
            previews: previews,
            keeper: keeper,
            loginItem: loginItem,
            pickStartPage: { _ in startPage },
            shuffle: { $0 },
            waitBeforeFullDownload: .zero
        )
        self.root = root
        self.wallhaven = wallhaven
        self.unsplash = unsplash
        self.library = library
        self.keeper = keeper
        self.model = BrowserModel(
            settings: settings,
            favorites: FavoritesStore(fileURL: root.appending(path: "favorites.json")),
            dependencies: dependencies
        )
        self.model.isWindowOpen = windowOpen
    }

    /// Waits until background work started by the last action has finished.
    func settle() async {
        await model.loadTask?.value
        await model.previewTask?.value
        await model.reportTask?.value
    }
}
