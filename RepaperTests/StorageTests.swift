import Foundation
import Testing
@testable import Repaper

struct ImageLibraryTests {
    let root: URL
    let downloader = FakeDownloader()
    let library: ImageLibrary

    init() throws {
        root = try makeTemporaryDirectory()
        library = ImageLibrary(
            cacheDirectory: root.appending(path: "cache"),
            desktopDirectory: root.appending(path: "desktop"),
            downloadsDirectory: root.appending(path: "downloads"),
            downloader: downloader
        )
    }

    private func names(in folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: folder).path)) ?? []).sorted()
    }

    @Test func downloadsAFileOnceAndThenReusesIt() async throws {
        let wallpaper = makeWallpaper("a")

        let first = try await library.fullImage(for: wallpaper)
        let second = try await library.fullImage(for: wallpaper)

        #expect(first == second)
        #expect(first.lastPathComponent == "wallhaven-a.png")
        #expect(await downloader.fetchedURLs.count == 1)
        #expect(names(in: "cache") == ["wallhaven-a.png"])
    }

    /// A wallpaper's id comes from a website. If it were used as a file name untouched,
    /// an id full of "../" would walk out of the cache folder, and the app would write
    /// (and first delete) a file somewhere it has no business touching.
    @Test func aHostileIdCannotEscapeTheCacheFolder() async throws {
        let hostile = Wallpaper(
            id: "../../../escaped/../../oops",
            source: .wallhaven,
            thumbnailURL: URL(string: "https://example.test/t.jpg")!,
            previewURL: URL(string: "https://example.test/p.jpg")!,
            fullURL: URL(string: "https://example.test/f.png")!,
            fileExtension: "png/../../x",
            pageURL: URL(string: "https://example.test/page")!,
            width: 3840, height: 2400, author: nil, usageReportURL: nil
        )

        let file = try await library.fullImage(for: hostile)
        let installed = try library.installForDesktop(file)
        let saved = try library.saveCopy(of: file)

        #expect(hostile.fileName == "_________escaped_______oops.png_______x")
        #expect(file.deletingLastPathComponent().standardizedFileURL.path == root.appending(path: "cache").standardizedFileURL.path)
        #expect(installed.deletingLastPathComponent().standardizedFileURL.path == root.appending(path: "desktop").standardizedFileURL.path)
        #expect(saved.deletingLastPathComponent().standardizedFileURL.path == root.appending(path: "downloads").standardizedFileURL.path)
        // Nothing was created beside the three folders.
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() == ["cache", "desktop", "downloads"])
    }

    @Test func ordinaryIdsKeepTheirFileNames() {
        #expect(makeWallpaper("gwv563").fileName == "wallhaven-gwv563.png")
        #expect(makeWallpaper("Dwu85P9SOIk_x-1", source: .unsplash).fileName == "unsplash-Dwu85P9SOIk_x-1.png")
    }

    @Test func rejectsADownloadThatIsNotAPicture() async throws {
        let library = ImageLibrary(
            cacheDirectory: root.appending(path: "cache"),
            desktopDirectory: root.appending(path: "desktop"),
            downloadsDirectory: root.appending(path: "downloads"),
            downloader: FakeDownloader(body: Data("<html>blocked</html>".utf8))
        )

        await #expect(throws: WallpaperError.notAnImage) {
            try await library.fullImage(for: makeWallpaper("a"))
        }
        #expect(names(in: "cache").isEmpty)
    }

    @Test func aFailedDownloadLeavesNothingBehind() async throws {
        await downloader.fail(with: URLError(.timedOut))

        await #expect(throws: URLError.self) {
            try await library.fullImage(for: makeWallpaper("a"))
        }
        #expect(names(in: "cache").isEmpty)
    }

    @Test func savingTheSameWallpaperTwiceDoesNotMakeADuplicate() async throws {
        let cached = try await library.fullImage(for: makeWallpaper("a"))

        let first = try library.saveCopy(of: cached)
        let second = try library.saveCopy(of: cached)

        #expect(first == second)
        #expect(names(in: "downloads") == ["wallhaven-a.png"])
    }

    @Test func savingNeverOverwritesADifferentFileWithTheSameName() async throws {
        let cached = try await library.fullImage(for: makeWallpaper("a"))
        let downloads = root.appending(path: "downloads")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        try Data("something the user already had".utf8).write(to: downloads.appending(path: "wallhaven-a.png"))

        let saved = try library.saveCopy(of: cached)

        #expect(saved.lastPathComponent == "wallhaven-a 2.png")
        #expect(try String(contentsOf: downloads.appending(path: "wallhaven-a.png"), encoding: .utf8) == "something the user already had")
    }

    @Test func keepsOnlyTheNewestDesktopPictures() async throws {
        let fileManager = FileManager.default
        for (age, name) in ["a", "b", "c", "d"].enumerated() {
            let cached = try await library.fullImage(for: makeWallpaper(name))
            let installed = try library.installForDesktop(cached)
            // "a" is the newest, "d" the oldest.
            try fileManager.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(-age * 60))], ofItemAtPath: installed.path)
        }

        library.trimDesktopFiles(keeping: 2)

        #expect(names(in: "desktop") == ["wallhaven-a.png", "wallhaven-b.png"])
    }

    @Test func pruningRemovesTheOldestCachedFilesFirst() async throws {
        let fileManager = FileManager.default
        var sizeOfOne = 0
        for (age, name) in ["a", "b", "c"].enumerated() {
            let cached = try await library.fullImage(for: makeWallpaper(name))
            try fileManager.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(-age * 60))], ofItemAtPath: cached.path)
            sizeOfOne = try #require(try cached.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        }

        // Room for two files, not three.
        library.pruneCache(limitInBytes: sizeOfOne * 2 + 1)

        #expect(names(in: "cache") == ["wallhaven-a.png", "wallhaven-b.png"])
    }
}

@MainActor
struct FavoritesStoreTests {
    @Test func remembersFavoritesAfterARestart() throws {
        let file = try makeTemporaryDirectory().appending(path: "nested/favorites.json")
        let store = FavoritesStore(fileURL: file)
        let a = makeWallpaper("a")
        let b = makeWallpaper("b", source: .unsplash)

        store.toggle(a)
        store.toggle(b)
        #expect(store.wallpapers == [b, a])
        #expect(store.contains(a))

        // A second store reading the same file stands in for quitting and reopening the app.
        let reopened = FavoritesStore(fileURL: file)
        #expect(reopened.wallpapers == [b, a])

        reopened.toggle(a)
        #expect(FavoritesStore(fileURL: file).wallpapers == [b])
    }

    @Test func aDamagedFileStartsEmptyInsteadOfCrashing() throws {
        let file = try makeTemporaryDirectory().appending(path: "favorites.json")
        try Data("not json".utf8).write(to: file)

        #expect(FavoritesStore(fileURL: file).wallpapers.isEmpty)
    }
}

@MainActor
struct AppSettingsTests {
    private func makeDefaults() -> UserDefaults {
        let suite = "RepaperTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func startsWithWallhavenAndTopPicks() {
        let settings = AppSettings(defaults: makeDefaults())

        #expect(settings.source == .wallhaven)
        #expect(settings.category == .top)
        #expect(settings.hasUnsplashKey == false)
    }

    @Test func remembersChoices() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.unsplashAccessKey = "key"
        settings.source = .unsplash
        settings.category = .ocean

        let reopened = AppSettings(defaults: defaults)

        #expect(reopened.source == .unsplash)
        #expect(reopened.category == .ocean)
        #expect(reopened.unsplashAccessKey == "key")
    }

    @Test func neverStartsOnUnsplashWithoutAKey() {
        let defaults = makeDefaults()
        defaults.set("unsplash", forKey: "source")

        #expect(AppSettings(defaults: defaults).source == .wallhaven)
    }
}

struct PreviewLoaderTests {
    @Test func shrinksPicturesAndRemembersThem() async throws {
        let http = StubHTTP { _ in (200, makePNG(width: 800, height: 500)) }
        let loader = PreviewLoader(http: http)
        let url = URL(string: "https://example.test/big.png")!

        let image = try await loader.image(at: url, maxPixelSize: 200)
        _ = try await loader.image(at: url, maxPixelSize: 200)

        #expect(image.width == 200)
        #expect(image.height == 125)
        #expect(http.requests.count == 1)
    }

    @Test func readsPicturesFromDisk() async throws {
        let file = try makeTemporaryDirectory().appending(path: "big.png")
        try makePNG(width: 800, height: 500).write(to: file)

        let image = try await PreviewLoader(http: StubHTTP(body: "")).image(fromFile: file, maxPixelSize: 400)

        #expect(image.width == 400)
    }

    @Test func rejectsThingsThatAreNotPictures() async {
        let loader = PreviewLoader(http: StubHTTP(body: "<html></html>"))
        await #expect(throws: WallpaperError.notAnImage) {
            try await loader.image(at: URL(string: "https://example.test/page")!, maxPixelSize: 200)
        }
        await #expect(throws: WallpaperError.server(status: 404)) {
            try await PreviewLoader(http: StubHTTP(status: 404, body: "")).image(at: URL(string: "https://example.test/gone")!, maxPixelSize: 200)
        }
    }
}
