import Foundation
import Testing
@testable import Repaper

@MainActor
struct BrowserModelTests {
    let a = makeWallpaper("a")
    let b = makeWallpaper("b")
    let c = makeWallpaper("c")
    let d = makeWallpaper("d")

    // MARK: - Loading and moving

    @Test func startShowsTheFirstWallpaper() async throws {
        let harness = try Harness(pages: [1: [a, b]])

        await harness.model.start()
        await harness.settle()

        #expect(harness.model.phase == .ready)
        #expect(harness.model.current == a)
        #expect(harness.model.previewMatchesCurrent)
        #expect(harness.model.isPreviewLoading == false)
        #expect(harness.model.canGoBack == false)
    }

    @Test func nextAndPreviousMoveThroughTheList() async throws {
        let harness = try Harness(pages: [1: [a, b, c, d]])
        await harness.model.start()

        await harness.model.next()
        #expect(harness.model.current == b)
        #expect(harness.model.canGoBack)

        harness.model.previous()
        #expect(harness.model.current == a)

        harness.model.previous()
        #expect(harness.model.current == a)

        await harness.model.next()
        #expect(harness.model.current == b)
    }

    @Test func nextFetchesAnotherPageAtTheEnd() async throws {
        let harness = try Harness(pages: [1: [a], 2: [b]])
        await harness.model.start()

        await harness.model.next()
        await harness.settle()

        #expect(harness.model.current == b)
        #expect(await harness.wallhaven.requestedPages.prefix(2) == [1, 2])
    }

    @Test func wallpapersAlreadySeenAreNotShownTwice() async throws {
        let harness = try Harness(pages: [1: [a, b], 2: [b, c]])
        await harness.model.start()

        await harness.model.next()
        await harness.model.next()
        await harness.settle()

        #expect(harness.model.items == [a, b, c])
        #expect(harness.model.current == c)
    }

    @Test func aRandomStartPagePastTheEndWrapsAroundToPageOne() async throws {
        let harness = try Harness(pages: [1: [a, b]], startPages: 1...8, startPage: 7)

        await harness.model.start()

        #expect(harness.model.current == a)
        #expect(await harness.wallhaven.requestedPages == [7, 1])
    }

    @Test func runningOutOfWallpapersSaysSo() async throws {
        let harness = try Harness(pages: [1: [a]])
        await harness.model.start()

        await harness.model.next()

        #expect(harness.model.current == a)
        #expect(harness.model.notice?.kind == .info)
    }

    @Test func aFailedFirstLoadShowsAMessageAndCanBeRetried() async throws {
        let harness = try Harness(pages: [1: [a]])
        await harness.wallhaven.fail(with: URLError(.notConnectedToInternet))

        await harness.model.start()
        #expect(harness.model.phase == .failed("You appear to be offline."))
        #expect(harness.model.current == nil)

        await harness.wallhaven.fail(with: nil)
        await harness.model.reload()
        #expect(harness.model.phase == .ready)
        #expect(harness.model.current == a)
    }

    @Test func aFailedLaterPageKeepsTheCurrentWallpaper() async throws {
        let harness = try Harness(pages: [1: [a]])
        await harness.model.start()
        await harness.wallhaven.fail(with: WallpaperError.rateLimited(.wallhaven))

        await harness.model.next()

        #expect(harness.model.current == a)
        #expect(harness.model.phase == .ready)
        #expect(harness.model.notice?.kind == .error)
    }

    @Test func choosingACategoryStartsAFreshList() async throws {
        let harness = try Harness(pages: [1: [a, b]])
        await harness.model.start()
        await harness.model.next()

        await harness.model.select(category: .space)

        #expect(harness.model.settings.category == .space)
        #expect(harness.model.index == 0)
        #expect(harness.model.current == a)
        #expect(await harness.wallhaven.requestedCategories.last == .space)
    }

    @Test func choosingASourceLoadsFromThatSource() async throws {
        let photo = makeWallpaper("photo", source: .unsplash)
        let harness = try Harness(pages: [1: [a]], unsplashPages: [1: [photo]]) { $0.unsplashAccessKey = "key" }
        await harness.model.start()

        await harness.model.select(source: .unsplash)

        #expect(harness.model.settings.source == .unsplash)
        #expect(harness.model.current == photo)
    }

    @Test func aPreviewThatFailsTwiceIsReported() async throws {
        let harness = try Harness(pages: [1: [a]], previews: FakePreviews(failingURLs: [a.previewURL]))
        await harness.downloader.fail(with: URLError(.timedOut))

        await harness.model.start()
        await harness.settle()

        #expect(harness.model.previewFailed)
        #expect(harness.model.preview == nil)
        #expect(harness.model.isPreviewLoading == false)
    }

    // MARK: - Window open and closed

    @Test func theFullFileWaitsUntilTheWindowIsOpen() async throws {
        let harness = try Harness(pages: [1: [a, b]], windowOpen: false)

        // Like launching at login: the list and small preview load, the big file does not.
        await harness.model.start()
        await harness.settle()
        #expect(harness.model.previewMatchesCurrent)
        #expect(harness.model.isPreviewLoading == false)
        #expect(await harness.downloader.fetchedURLs.isEmpty)

        await harness.model.windowOpened()
        await harness.settle()
        #expect(await harness.downloader.fetchedURLs == [a.fullURL])

        // Closing and opening again does not download it a second time.
        harness.model.windowClosed()
        await harness.model.windowOpened()
        await harness.settle()
        #expect(await harness.downloader.fetchedURLs == [a.fullURL])
    }

    @Test func openingTheWindowRetriesAFailedLoad() async throws {
        let harness = try Harness(pages: [1: [a]], windowOpen: false)
        await harness.wallhaven.fail(with: URLError(.notConnectedToInternet))
        await harness.model.start()
        #expect(harness.model.current == nil)

        await harness.wallhaven.fail(with: nil)
        await harness.model.windowOpened()

        #expect(harness.model.phase == .ready)
        #expect(harness.model.current == a)
    }

    // MARK: - Set as wallpaper

    @Test func applyHandsADownloadedFileToTheDesktop() async throws {
        let harness = try Harness(pages: [1: [a, b]])
        await harness.model.start()

        await harness.model.apply()

        let applied = try #require(harness.desktop.appliedFiles.first)
        #expect(harness.desktop.appliedFiles.count == 1)
        #expect(applied.lastPathComponent == "wallhaven-a.png")
        #expect(applied.deletingLastPathComponent().lastPathComponent == "desktop")
        #expect(FileManager.default.fileExists(atPath: applied.path))
        #expect(harness.model.isCurrentApplied)
        #expect(harness.model.applyingID == nil)
        #expect(harness.model.notice == nil)

        await harness.model.next()
        #expect(harness.model.isCurrentApplied == false)
    }

    /// The bug this guards against: "Set as wallpaper" was pressed while a full-screen
    /// app was in front. macOS only changed that app's Space, so the real desktop never
    /// got the wallpaper and the button seemed to do nothing.
    @Test func aWallpaperSetBehindAFullScreenAppReachesTheDesktopLater() async throws {
        let harness = try Harness(pages: [1: [a]])
        harness.desktop.isFullScreenAppInFront = true
        await harness.model.start()

        await harness.model.apply()

        #expect(harness.model.isCurrentApplied)
        #expect(harness.model.notice?.kind == .info)
        let file = try #require(harness.desktop.appliedFiles.first)

        // The user leaves the full-screen app. Their desktop still shows the old wallpaper.
        harness.desktop.isFullScreenAppInFront = false
        harness.desktop.showing = [FakeDesktop.aerial]
        harness.keeper.spaceChanged()

        #expect(harness.desktop.showing == [file])
        #expect(harness.desktop.appliedFiles == [file, file])
    }

    @Test func applyOnANormalDesktopShowsNoExtraMessage() async throws {
        let harness = try Harness(pages: [1: [a]])
        await harness.model.start()

        await harness.model.apply()

        #expect(harness.model.notice == nil)
    }

    @Test func applyReportsADownloadProblem() async throws {
        let harness = try Harness(pages: [1: [a]])
        await harness.downloader.fail(with: URLError(.notConnectedToInternet))
        await harness.model.start()

        await harness.model.apply()

        #expect(harness.desktop.appliedFiles.isEmpty)
        #expect(harness.model.isCurrentApplied == false)
        #expect(harness.model.notice == .error("Could not set this wallpaper. You appear to be offline."))

        // A second try starts a new download instead of repeating the old failure.
        await harness.downloader.fail(with: nil)
        await harness.model.apply()
        #expect(harness.model.isCurrentApplied)
    }

    @Test func applyReportsWhenMacOSRefuses() async throws {
        struct Refused: LocalizedError { var errorDescription: String? { "macOS said no." } }
        let harness = try Harness(pages: [1: [a]])
        harness.desktop.failure = Refused()
        await harness.model.start()

        await harness.model.apply()

        #expect(harness.model.isCurrentApplied == false)
        #expect(harness.model.notice == .error("Could not set this wallpaper. macOS said no."))
    }

    @Test func theFullFileIsDownloadedOnlyOnce() async throws {
        let harness = try Harness(pages: [1: [a]])
        await harness.model.start()
        await harness.settle()

        await harness.model.apply()
        await harness.model.saveToDownloads()

        #expect(await harness.downloader.fetchedURLs == [a.fullURL])
    }

    // MARK: - Download and favorites

    @Test func downloadPutsACopyInDownloads() async throws {
        let harness = try Harness(pages: [1: [a]])
        await harness.model.start()
        #expect(harness.model.savedFileForCurrent == nil)

        await harness.model.saveToDownloads()

        let saved = try #require(harness.model.savedFileForCurrent)
        #expect(saved.path == harness.root.appending(path: "downloads/wallhaven-a.png").path)
        #expect(FileManager.default.fileExists(atPath: saved.path))
        #expect(harness.model.downloadingID == nil)
    }

    @Test func usingAnUnsplashPhotoIsReportedToUnsplash() async throws {
        let photo = makeWallpaper("photo", source: .unsplash, usageReportURL: URL(string: "https://example.test/report"))
        let harness = try Harness(unsplashPages: [1: [photo]]) {
            $0.unsplashAccessKey = "key"
            $0.source = .unsplash
        }
        await harness.model.start()

        await harness.model.apply()
        await harness.settle()

        #expect(await harness.unsplash.reported == [photo])
    }

    @Test func favoritesCanBeToggledAndOpened() async throws {
        let harness = try Harness(pages: [1: [a, b]])
        await harness.model.start()

        harness.model.toggleFavorite()
        #expect(harness.model.isCurrentFavorite)
        #expect(harness.model.favorites.wallpapers == [a])

        // Opening a favorite that is not in the list puts it right after the current one.
        harness.model.show(d)
        #expect(harness.model.current == d)
        #expect(harness.model.items == [a, d, b])
        #expect(harness.model.isCurrentFavorite == false)

        // Opening one that is already in the list just jumps to it.
        harness.model.show(a)
        #expect(harness.model.current == a)
        #expect(harness.model.items == [a, d, b])

        harness.model.toggleFavorite()
        #expect(harness.model.favorites.wallpapers.isEmpty)
    }

    // MARK: - Settings

    @Test func aWorkingUnsplashKeyIsSaved() async throws {
        let harness = try Harness(unsplashPages: [1: [makeWallpaper("photo", source: .unsplash)]])

        let problem = await harness.model.saveUnsplashKey("  good-key\n")

        #expect(problem == nil)
        #expect(harness.model.settings.unsplashAccessKey == "good-key")
    }

    @Test func aRejectedUnsplashKeyIsNotSaved() async throws {
        let harness = try Harness()
        await harness.unsplash.fail(with: WallpaperError.invalidAPIKey)

        let problem = await harness.model.saveUnsplashKey("bad-key")

        #expect(problem == "Unsplash did not accept this access key.")
        #expect(harness.model.settings.hasUnsplashKey == false)
    }

    @Test func removingTheKeyFallsBackToWallhaven() async throws {
        let harness = try Harness(pages: [1: [a]], unsplashPages: [1: [makeWallpaper("photo", source: .unsplash)]]) {
            $0.unsplashAccessKey = "key"
            $0.source = .unsplash
        }
        await harness.model.start()

        let problem = await harness.model.saveUnsplashKey("")

        #expect(problem == nil)
        #expect(harness.model.settings.source == .wallhaven)
        #expect(harness.model.settings.hasUnsplashKey == false)
        #expect(harness.model.current == a)
    }

    @Test func openAtLoginFollowsWhatMacOSReports() async throws {
        struct Denied: LocalizedError { var errorDescription: String? { "Not allowed." } }
        let harness = try Harness()

        #expect(harness.model.setOpensAtLogin(true) == nil)
        #expect(harness.model.opensAtLogin)

        harness.loginItem.failure = Denied()
        #expect(harness.model.setOpensAtLogin(false) == "Not allowed.")
        #expect(harness.model.opensAtLogin)
    }
}
