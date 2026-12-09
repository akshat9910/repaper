import Foundation
import Testing
@testable import Repaper

// These tests talk to the real websites. They are skipped unless asked for, so the
// normal test run works offline and does not use up any request limits.
//
// Wallhaven:  TEST_RUNNER_LIVE_API=1 xcodebuild test ...
// Unsplash:   TEST_RUNNER_UNSPLASH_ACCESS_KEY=your-key xcodebuild test ...

private let environment = ProcessInfo.processInfo.environment

@Suite(.enabled(if: environment["LIVE_API"] == "1"))
struct LiveWallhavenTests {
    let session = URLSession(configuration: .ephemeral)

    @Test func everyCategoryReturnsBigLandscapeWallpapers() async throws {
        let source = WallhavenSource(http: session)
        for category in WallpaperCategory.allCases {
            let wallpapers = try await source.wallpapers(in: category, page: 1)
            print("LIVE wallhaven \(category.title): \(wallpapers.count) wallpapers")
            #expect(wallpapers.count >= 10, "\(category.title) returned only \(wallpapers.count)")
            #expect(wallpapers.allSatisfy { $0.width >= 2560 && $0.width > $0.height })
        }
    }

    @Test func aPreviewAndAFullFileReallyDownload() async throws {
        let wallpapers = try await WallhavenSource(http: session).wallpapers(in: .top, page: 1)
        let wallpaper = try #require(wallpapers.first)
        let previews = PreviewLoader(http: session)

        let small = try await previews.image(at: wallpaper.previewURL, maxPixelSize: 1024)
        #expect(small.width > 100)

        let root = try makeTemporaryDirectory()
        let library = ImageLibrary(
            cacheDirectory: root.appending(path: "cache"),
            desktopDirectory: root.appending(path: "desktop"),
            downloadsDirectory: root.appending(path: "downloads"),
            downloader: session
        )
        let file = try await library.fullImage(for: wallpaper)
        let sharp = try await previews.image(fromFile: file, maxPixelSize: 1024)
        let bytes = try #require(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        print("LIVE wallhaven full file: \(wallpaper.resolutionText), \(bytes / 1024) KB, preview \(small.width)x\(small.height) -> \(sharp.width)x\(sharp.height)")
        #expect(sharp.width == 1024)
        try? FileManager.default.removeItem(at: root)
    }
}

@Suite(.enabled(if: !(environment["UNSPLASH_ACCESS_KEY"] ?? "").isEmpty))
struct LiveUnsplashTests {
    let session = URLSession(configuration: .ephemeral)

    @Test func topicAndSearchBothReturnPhotos() async throws {
        let source = UnsplashSource(http: session, accessKey: environment["UNSPLASH_ACCESS_KEY"] ?? "")

        let top = try await source.wallpapers(in: .top, page: 1)
        let mountains = try await source.wallpapers(in: .mountains, page: 1)

        print("LIVE unsplash: top \(top.count), mountains \(mountains.count)")
        #expect(!top.isEmpty)
        #expect(!mountains.isEmpty)
        #expect(top.allSatisfy { $0.author != nil && $0.usageReportURL != nil })
    }
}
