import SwiftUI

@main
struct RepaperApp: App {
    @State private var model: BrowserModel

    init() {
        let model = AppEnvironment.makeModel()
        _model = State(initialValue: model)

        // Start fetching at launch, so wallpapers are ready the first time the window opens.
        if !AppEnvironment.isRunningTests {
            Task { await model.start() }
        }
    }

    var body: some Scene {
        MenuBarExtra("Repaper", systemImage: "photo.on.rectangle.angled") {
            PopoverView()
                .environment(model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Builds the real versions of everything the model needs.
@MainActor
enum AppEnvironment {
    /// True when the app was started by the test runner. Tests bring their own fake
    /// network and folders, so the real app must stay quiet while they run.
    static let isRunningTests = ProcessInfo.processInfo.environment.keys.contains {
        $0.hasPrefix("XCTest") || $0.hasPrefix("XCInject")
    }

    /// Held here so it lives as long as the app does.
    private static var keeperDriver: KeeperDriver?

    static func makeModel() -> BrowserModel {
        let fileManager = FileManager.default
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Repaper", directoryHint: .isDirectory)
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "Repaper/FullImages", directoryHint: .isDirectory)
        let downloads = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask)[0]

        let session = makeSession()
        let library = ImageLibrary(
            cacheDirectory: caches,
            desktopDirectory: support.appending(path: "Desktop", directoryHint: .isDirectory),
            downloadsDirectory: downloads,
            downloader: session
        )

        if !isRunningTests {
            // Full-size files are big. Keep the cache under about 500 MB.
            Task.detached(priority: .background) {
                library.pruneCache(limitInBytes: 500 * 1024 * 1024)
            }
        }

        let keeper = WallpaperKeeper(desktop: SystemDesktopWallpaper())
        if !isRunningTests {
            keeper.resumeIfPossible()
            let driver = KeeperDriver(keeper: keeper)
            driver.start()
            keeperDriver = driver
        }

        let dependencies = BrowserModel.Dependencies(
            makeSource: { kind, unsplashKey -> any WallpaperSource in
                switch kind {
                case .wallhaven:
                    return WallhavenSource(http: session)
                case .unsplash:
                    return UnsplashSource(http: session, accessKey: unsplashKey)
                }
            },
            library: library,
            previews: PreviewLoader(http: session),
            keeper: keeper,
            loginItem: SystemLoginItem()
        )
        return BrowserModel(
            settings: AppSettings(),
            favorites: FavoritesStore(fileURL: support.appending(path: "favorites.json")),
            dependencies: dependencies
        )
    }

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        // Keeps small preview images on disk, so they are not downloaded twice.
        configuration.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024)
        return URLSession(configuration: configuration)
    }
}
