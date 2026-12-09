import AppKit

/// Feeds the keeper the three signals it needs from macOS:
/// a Space came to the front, the screens changed, and a slow clock tick.
@MainActor
final class KeeperDriver {
    private let keeper: WallpaperKeeper
    private var observers: [any NSObjectProtocol] = []
    private var followUp: Task<Void, Never>?
    private var clock: Task<Void, Never>?

    init(keeper: WallpaperKeeper) {
        self.keeper = keeper
    }

    func start() {
        // Both notifications are asked for on the main queue, which is where the
        // main actor runs. That is what makes `assumeIsolated` safe here.
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceChanged() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceChanged() }
        })

        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                self?.keeper.check()
            }
        }
    }

    private func spaceChanged() {
        keeper.spaceChanged()

        // macOS announces the switch while the slide animation is still starting. Look
        // again shortly after, in case it had not yet updated which picture is in front.
        followUp?.cancel()
        followUp = Task { [keeper] in
            for pause in [Duration.milliseconds(600), .milliseconds(900)] {
                try? await Task.sleep(for: pause)
                if Task.isCancelled { return }
                keeper.spaceChanged()
            }
        }
    }
}
