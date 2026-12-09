import CoreGraphics
import Foundation
import Observation

/// A short line of text shown under the buttons.
struct Notice: Equatable {
    enum Kind { case info, error }

    let kind: Kind
    let text: String

    static func info(_ text: String) -> Notice { Notice(kind: .info, text: text) }
    static func error(_ text: String) -> Notice { Notice(kind: .error, text: text) }
}

/// The brain of the app. It remembers which wallpapers were fetched and which one is
/// on screen, and it runs the action behind every button. The views only read from it.
@MainActor
@Observable
final class BrowserModel {
    /// The outside pieces the model needs. Tests swap these for fakes.
    struct Dependencies {
        var makeSource: @MainActor (SourceKind, _ unsplashKey: String) -> any WallpaperSource
        var library: ImageLibrary
        var previews: any PreviewLoading
        var keeper: WallpaperKeeper
        var loginItem: any LoginItemControlling
        var pickStartPage: @MainActor (ClosedRange<Int>) -> Int = { Int.random(in: $0) }
        var shuffle: @MainActor ([Wallpaper]) -> [Wallpaper] = { $0.shuffled() }
        /// How long a wallpaper must stay on screen before its full-size file is fetched.
        /// This stops quick flicking from starting a big download for every wallpaper.
        var waitBeforeFullDownload: Duration = .milliseconds(700)
    }

    enum Phase: Equatable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    static let previewPixelSize = 1024
    static let thumbnailPixelSize = 400

    let settings: AppSettings
    let favorites: FavoritesStore

    /// Every wallpaper seen in this session, in the order it was shown.
    private(set) var items: [Wallpaper] = []
    /// Position of the wallpaper on screen inside `items`.
    private(set) var index = 0
    private(set) var phase: Phase = .idle

    private(set) var preview: CGImage?
    /// Which wallpaper `preview` is a picture of. It can lag behind `current` for a moment.
    private(set) var previewID: Wallpaper.ID?
    private(set) var isPreviewLoading = false
    private(set) var previewFailed = false

    private(set) var applyingID: Wallpaper.ID?
    private(set) var appliedID: Wallpaper.ID?
    private(set) var downloadingID: Wallpaper.ID?
    private(set) var savedFiles: [Wallpaper.ID: URL] = [:]
    private(set) var opensAtLogin: Bool
    var notice: Notice?

    /// Full-size files are only fetched while the window is open. Without this, an app
    /// that opens at login would download a big picture every day that nobody looks at.
    @ObservationIgnored var isWindowOpen = false

    private let dependencies: Dependencies
    /// The wallpaper whose sharp, full-quality preview is on screen.
    @ObservationIgnored private var sharpID: Wallpaper.ID?
    @ObservationIgnored private var activeSource: (any WallpaperSource)?
    @ObservationIgnored private var nextPage = 1
    @ObservationIgnored private var seenIDs: Set<Wallpaper.ID> = []
    /// Goes up by one on every reload. Late answers from an older reload are thrown away.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var fullDownloads: [Wallpaper.ID: Task<URL, any Error>] = [:]
    @ObservationIgnored private(set) var loadTask: Task<Void, Never>?
    @ObservationIgnored private(set) var previewTask: Task<Void, Never>?
    @ObservationIgnored private(set) var reportTask: Task<Void, Never>?

    init(settings: AppSettings, favorites: FavoritesStore, dependencies: Dependencies) {
        self.settings = settings
        self.favorites = favorites
        self.dependencies = dependencies
        self.opensAtLogin = dependencies.loginItem.isEnabled
    }

    // MARK: - What the views read

    var current: Wallpaper? {
        items.indices.contains(index) ? items[index] : nil
    }

    var canGoBack: Bool { index > 0 }

    var previewMatchesCurrent: Bool {
        preview != nil && previewID == current?.id
    }

    var isCurrentApplied: Bool {
        current != nil && appliedID == current?.id
    }

    var isCurrentFavorite: Bool {
        current.map { favorites.contains($0) } ?? false
    }

    var savedFileForCurrent: URL? {
        guard let id = current?.id, let file = savedFiles[id],
              FileManager.default.fileExists(atPath: file.path)
        else { return nil }
        return file
    }

    // MARK: - Window opening and closing

    func windowOpened() async {
        isWindowOpen = true
        if items.isEmpty {
            // Nothing to show, for example because the Mac was offline at login. Try now.
            await start()
        } else if sharpID != current?.id {
            // The small preview was loaded while the window was closed. Finish the job.
            showCurrent()
        }
    }

    func windowClosed() {
        isWindowOpen = false
    }

    // MARK: - Loading the list

    /// Loads the first wallpapers, unless some are already loaded or loading.
    func start() async {
        guard items.isEmpty, phase != .loading else { return }
        await reload()
    }

    /// Forgets the current list and starts again from a fresh page.
    func reload() async {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        previewTask?.cancel()
        previewTask = nil

        items = []
        index = 0
        seenIDs = []
        preview = nil
        previewID = nil
        sharpID = nil
        isPreviewLoading = false
        previewFailed = false
        notice = nil
        cancelUnneededDownloads()

        let source = dependencies.makeSource(settings.source, settings.unsplashAccessKey)
        activeSource = source
        nextPage = dependencies.pickStartPage(source.startPages)
        await loadMore()
    }

    func select(category: WallpaperCategory) async {
        guard category != settings.category else { return }
        settings.category = category
        await reload()
    }

    func select(source: SourceKind) async {
        guard source != settings.source else { return }
        settings.source = source
        await reload()
    }

    /// Fetches the next page. If a fetch is already running, waits for that one
    /// instead of starting a second.
    private func loadMore() async {
        if let running = loadTask {
            await running.value
            return
        }
        let generation = generation
        let task = Task { await fetchNextBatch(generation: generation) }
        loadTask = task
        await task.value
        if loadTask == task {
            loadTask = nil
        }
    }

    private func fetchNextBatch(generation: Int) async {
        guard let source = activeSource else { return }
        let category = settings.category
        let isFirstBatch = items.isEmpty
        if isFirstBatch {
            phase = .loading
        }

        do {
            var fresh: [Wallpaper] = []
            var pagesTried = 0
            while fresh.isEmpty, pagesTried < 3 {
                pagesTried += 1
                let page = nextPage
                let batch = try await source.wallpapers(in: category, page: page)
                guard generation == self.generation else { return }

                if batch.isEmpty {
                    // Page 1 being empty means there is nothing at all. Any other empty
                    // page means we ran past the last one, so go around to the start.
                    if page == 1 { break }
                    nextPage = 1
                    continue
                }
                nextPage = page + 1
                fresh = dependencies.shuffle(batch.filter { seenIDs.insert($0.id).inserted })
            }

            guard !fresh.isEmpty else {
                if items.isEmpty {
                    phase = .failed("No wallpapers found here. Try another category.")
                }
                return
            }
            let listWasEmpty = items.isEmpty
            items.append(contentsOf: fresh)
            phase = .ready
            if listWasEmpty {
                showCurrent()
            }
        } catch {
            guard generation == self.generation else { return }
            if items.isEmpty {
                phase = .failed(userMessage(for: error))
            } else {
                notice = .error(userMessage(for: error))
            }
        }
    }

    // MARK: - Moving between wallpapers

    func next() async {
        guard !items.isEmpty else {
            await reload()
            return
        }
        notice = nil

        if index + 1 >= items.count {
            await loadMore()
            guard index + 1 < items.count else {
                if notice == nil {
                    notice = .info("That is everything here for now. Try another category.")
                }
                return
            }
        }
        index += 1
        showCurrent()

        // Running low: fetch the next page in the background, before it is needed.
        if items.count - index <= 3 {
            Task { await loadMore() }
        }
    }

    func previous() {
        guard canGoBack else { return }
        notice = nil
        index -= 1
        showCurrent()
    }

    /// Jumps to one specific wallpaper. Used when the user picks a favorite.
    func show(_ wallpaper: Wallpaper) {
        notice = nil
        if let existing = items.firstIndex(where: { $0.id == wallpaper.id }) {
            index = existing
        } else if items.isEmpty {
            items = [wallpaper]
            index = 0
        } else {
            items.insert(wallpaper, at: index + 1)
            index += 1
        }
        seenIDs.insert(wallpaper.id)
        phase = .ready
        showCurrent()
    }

    // MARK: - Preview image

    private func showCurrent() {
        previewTask?.cancel()
        previewTask = nil
        cancelUnneededDownloads()
        previewFailed = false

        guard let wallpaper = current else {
            preview = nil
            previewID = nil
            isPreviewLoading = false
            return
        }
        isPreviewLoading = true
        previewTask = Task { await loadPreview(for: wallpaper) }
        warmUpNextPreview()
    }

    private func loadPreview(for wallpaper: Wallpaper) async {
        // Step 1: the small preview. It is a few kilobytes, so it appears almost at once.
        do {
            let small = try await dependencies.previews.image(at: wallpaper.previewURL, maxPixelSize: Self.previewPixelSize)
            guard isStillOnScreen(wallpaper) else { return }
            preview = small
            previewID = wallpaper.id
        } catch {
            guard isStillOnScreen(wallpaper) else { return }
            // Not fatal: step 2 may still succeed. Drop the previous wallpaper's picture.
            preview = nil
            previewID = nil
        }

        // Step 2: if the user stays on this wallpaper, fetch the full file and show a
        // sharp version. The same file is then ready for "Set as wallpaper".
        try? await Task.sleep(for: dependencies.waitBeforeFullDownload)
        guard isStillOnScreen(wallpaper) else { return }
        guard isWindowOpen else {
            // Nobody is looking. `windowOpened` picks this up again later.
            isPreviewLoading = false
            return
        }
        do {
            let file = try await fullImage(for: wallpaper)
            let sharp = try await dependencies.previews.image(fromFile: file, maxPixelSize: Self.previewPixelSize)
            guard isStillOnScreen(wallpaper) else { return }
            preview = sharp
            previewID = wallpaper.id
            sharpID = wallpaper.id
        } catch {
            guard isStillOnScreen(wallpaper) else { return }
            if previewID != wallpaper.id {
                previewFailed = true
            }
        }
        isPreviewLoading = false
    }

    private func isStillOnScreen(_ wallpaper: Wallpaper) -> Bool {
        !Task.isCancelled && current?.id == wallpaper.id
    }

    /// Loads the small preview of the following wallpaper ahead of time, so "next" feels instant.
    private func warmUpNextPreview() {
        guard items.indices.contains(index + 1) else { return }
        let url = items[index + 1].previewURL
        let previews = dependencies.previews
        Task { _ = try? await previews.image(at: url, maxPixelSize: Self.previewPixelSize) }
    }

    func thumbnail(for wallpaper: Wallpaper) async -> CGImage? {
        try? await dependencies.previews.image(at: wallpaper.thumbnailURL, maxPixelSize: Self.thumbnailPixelSize)
    }

    // MARK: - Full-size files

    /// Gets the full-size file. If a download of the same wallpaper is already running
    /// (for example the one started for the sharp preview), it joins that download.
    private func fullImage(for wallpaper: Wallpaper) async throws -> URL {
        let task: Task<URL, any Error>
        if let running = fullDownloads[wallpaper.id] {
            task = running
        } else {
            let library = dependencies.library
            task = Task { try await library.fullImage(for: wallpaper) }
            fullDownloads[wallpaper.id] = task
        }
        do {
            return try await task.value
        } catch {
            // Forget a failed download, so trying again starts a new one.
            if fullDownloads[wallpaper.id] == task {
                fullDownloads[wallpaper.id] = nil
            }
            throw error
        }
    }

    /// Stops downloads nobody is waiting for: anything that is not on screen and is
    /// not being applied or saved right now.
    private func cancelUnneededDownloads() {
        let needed = Set([current?.id, applyingID, downloadingID].compactMap { $0 })
        for (id, task) in fullDownloads where !needed.contains(id) {
            task.cancel()
            fullDownloads[id] = nil
        }
    }

    // MARK: - Button actions

    func apply() async {
        guard let wallpaper = current, applyingID == nil else { return }
        notice = nil
        applyingID = wallpaper.id
        defer { applyingID = nil }

        do {
            let cached = try await fullImage(for: wallpaper)
            let file = try dependencies.library.installForDesktop(cached)
            try dependencies.keeper.keep(file)
            dependencies.library.trimDesktopFiles()
            appliedID = wallpaper.id
            reportUse(of: wallpaper)
            if dependencies.keeper.isFullScreenAppInFront {
                // Without this, it looks like the button did nothing.
                notice = .info("Set. A full-screen app is covering your desktop, so you will see it when you switch to a desktop.")
            }
        } catch {
            notice = .error("Could not set this wallpaper. \(userMessage(for: error))")
        }
    }

    func saveToDownloads() async {
        guard let wallpaper = current, downloadingID == nil else { return }
        notice = nil
        downloadingID = wallpaper.id
        defer { downloadingID = nil }

        do {
            let cached = try await fullImage(for: wallpaper)
            savedFiles[wallpaper.id] = try dependencies.library.saveCopy(of: cached)
            reportUse(of: wallpaper)
        } catch {
            notice = .error("Could not save this wallpaper. \(userMessage(for: error))")
        }
    }

    func toggleFavorite() {
        guard let wallpaper = current else { return }
        favorites.toggle(wallpaper)
    }

    private func reportUse(of wallpaper: Wallpaper) {
        guard wallpaper.usageReportURL != nil else { return }
        let source = dependencies.makeSource(wallpaper.source, settings.unsplashAccessKey)
        reportTask = Task { await source.reportUse(of: wallpaper) }
    }

    // MARK: - Settings

    /// Saves a new Unsplash key after testing it with one real request.
    /// Returns `nil` when all went well, or a message explaining what is wrong.
    func saveUnsplashKey(_ typedKey: String) async -> String? {
        let key = typedKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if key.isEmpty {
            settings.unsplashAccessKey = ""
            if settings.source == .unsplash {
                settings.source = .wallhaven
                await reload()
            }
            return nil
        }

        do {
            _ = try await dependencies.makeSource(.unsplash, key).wallpapers(in: .top, page: 1)
        } catch {
            return userMessage(for: error)
        }
        settings.unsplashAccessKey = key
        if settings.source == .unsplash {
            await reload()
        }
        return nil
    }

    /// Returns `nil` when all went well, or a message explaining what is wrong.
    func setOpensAtLogin(_ enabled: Bool) -> String? {
        var problem: String?
        do {
            try dependencies.loginItem.setEnabled(enabled)
        } catch {
            problem = error.localizedDescription
        }
        opensAtLogin = dependencies.loginItem.isEnabled
        return problem
    }
}
