import AppKit
import SwiftUI
import Testing
@testable import Repaper

/// Draws the real screens into PNG files, using fake data. This catches a screen that
/// crashes or collapses to nothing, and the PNG files let a person look at the layout
/// without clicking through the app.
///
/// Files go to the folder named by SNAPSHOT_DIR, or to a temporary folder.
@MainActor
struct ScreenshotTests {
    static let folder: URL = {
        if let custom = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory.appending(path: "RepaperScreenshots", directoryHint: .isDirectory)
    }()

    private func capture(_ name: String, model: BrowserModel, pane: PopoverView.Pane = .browse, dark: Bool = false) async throws -> CGSize {
        let view = PopoverView(startingPane: pane)
            .environment(model)
            .background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 380, height: 420),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host

        // Let SwiftUI run its start-up tasks and settle its layout.
        try await Task.sleep(for: .milliseconds(500))
        let size = host.fittingSize
        window.setContentSize(size)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))

        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try png.write(to: Self.folder.appending(path: "\(name).png"))
        window.contentView = nil
        return size
    }

    @Test func browseScreen() async throws {
        let harness = try Harness(pages: [1: [makeWallpaper("a"), makeWallpaper("b")]])
        await harness.model.start()
        await harness.settle()

        let size = try await capture("browse-light", model: harness.model)

        #expect(size.width == 380)
        #expect(size.height > 300)
    }

    @Test func browseScreenAfterUsingAnUnsplashPhoto() async throws {
        let photo = makeWallpaper("photo", source: .unsplash)
        let harness = try Harness(unsplashPages: [1: [photo, makeWallpaper("other", source: .unsplash)]]) {
            $0.unsplashAccessKey = "key"
            $0.source = .unsplash
            $0.category = .mountains
        }
        await harness.model.start()
        await harness.model.next()
        harness.model.previous()
        await harness.model.apply()
        await harness.model.saveToDownloads()
        harness.model.toggleFavorite()
        await harness.settle()

        let size = try await capture("browse-dark-used", model: harness.model, dark: true)

        #expect(size.height > 300)
    }

    @Test func browseScreenWhenOffline() async throws {
        let harness = try Harness()
        await harness.wallhaven.fail(with: URLError(.notConnectedToInternet))
        await harness.model.start()

        let size = try await capture("browse-offline", model: harness.model)

        #expect(size.height > 300)
    }

    @Test func browseScreenWithAProblemLine() async throws {
        let harness = try Harness(pages: [1: [makeWallpaper("a")]])
        await harness.downloader.fail(with: URLError(.timedOut))
        await harness.model.start()
        await harness.model.apply()

        let size = try await capture("browse-problem", model: harness.model)

        #expect(size.height > 300)
    }

    @Test func favoritesScreens() async throws {
        let harness = try Harness(pages: [1: [makeWallpaper("a")]])
        await harness.model.start()

        let empty = try await capture("favorites-empty", model: harness.model, pane: .favorites)
        #expect(empty.height > 200)

        for name in ["a", "b", "c"] {
            harness.model.favorites.toggle(makeWallpaper(name))
        }
        let filled = try await capture("favorites-filled", model: harness.model, pane: .favorites, dark: true)
        #expect(filled.height > 200)
    }

    @Test func settingsScreen() async throws {
        let harness = try Harness(pages: [1: [makeWallpaper("a")]])
        await harness.model.start()

        let withoutKey = try await capture("settings-no-key", model: harness.model, pane: .settings)
        #expect(withoutKey.height > 200)

        _ = await harness.model.saveUnsplashKey("a-working-key")
        let withKey = try await capture("settings-with-key", model: harness.model, pane: .settings, dark: true)
        #expect(withKey.height > 200)
    }
}
