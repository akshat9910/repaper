import Foundation
import Testing
@testable import Repaper

/// A clock that only moves when a test tells it to.
@MainActor
final class TestClock {
    var time = Date(timeIntervalSince1970: 1_700_000_000)

    /// Jumps past the keeper's quiet period that follows each of its own changes.
    func letThingsSettle() {
        time += WallpaperKeeper.settlingTime + 1
    }
}

@MainActor
struct WallpaperKeeperTests {
    let clock = TestClock()
    let desktop = FakeDesktop()
    let defaults: UserDefaults
    let folder: URL
    let chosen: URL
    let other = URL(fileURLWithPath: "/Users/someone/Pictures/holiday.jpg")

    init() throws {
        let suite = "RepaperTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        folder = try makeTemporaryDirectory()
        chosen = folder.appending(path: "chosen.png")
        try makePNG().write(to: chosen)
    }

    private func makeKeeper() -> WallpaperKeeper {
        WallpaperKeeper(desktop: desktop, defaults: defaults, now: { [clock] in clock.time })
    }

    // MARK: - Spreading to other Spaces

    @Test func setsTheWallpaperOnTheSpaceInFront() throws {
        let keeper = makeKeeper()

        try keeper.keep(chosen)

        #expect(desktop.showing == [chosen])
        #expect(keeper.file == chosen)
    }

    @Test func putsTheWallpaperOnEachSpaceTheUserArrivesOn() throws {
        let keeper = makeKeeper()
        try keeper.keep(chosen)

        // Space 2 still shows the old wallpaper.
        desktop.showing = [FakeDesktop.aerial]
        keeper.spaceChanged()
        #expect(desktop.showing == [chosen])

        // Space 3 shows some other picture. "Set as wallpaper" means everywhere.
        desktop.showing = [other]
        keeper.spaceChanged()
        #expect(desktop.showing == [chosen])

        #expect(desktop.appliedFiles.count == 3)
    }

    @Test func doesNotSetAgainOnASpaceThatAlreadyHasIt() throws {
        let keeper = makeKeeper()
        try keeper.keep(chosen)

        keeper.spaceChanged()
        keeper.spaceChanged()

        #expect(desktop.appliedFiles.count == 1)
    }

    @Test func handlesASecondScreenThatStillShowsTheOldWallpaper() throws {
        let keeper = makeKeeper()
        try keeper.keep(chosen)

        desktop.showing = [chosen, FakeDesktop.aerial]
        keeper.spaceChanged()

        #expect(desktop.showing == [chosen, chosen])
    }

    @Test func doesNothingBeforeTheUserSetsAWallpaper() {
        let keeper = makeKeeper()

        keeper.spaceChanged()
        keeper.check()

        #expect(desktop.appliedFiles.isEmpty)
        #expect(desktop.showing == [FakeDesktop.aerial])
    }

    @Test func aFailedSetIsNotRemembered() {
        struct Refused: Error {}
        let keeper = makeKeeper()
        desktop.failure = Refused()

        #expect(throws: Refused.self) { try keeper.keep(chosen) }

        #expect(keeper.file == nil)
        #expect(defaults.string(forKey: "keptWallpaperPath") == nil)
    }

    // MARK: - Standing down

    @Test func standsDownWhenTheUserPicksAWallpaperSomewhereElse() throws {
        let keeper = makeKeeper()
        try keeper.keep(chosen)
        clock.letThingsSettle()

        // The user opens System Settings and goes back to their old wallpaper.
        desktop.showing = [FakeDesktop.aerial]
        keeper.check()
        #expect(keeper.file == chosen)   // one odd reading is not enough
        keeper.check()
        #expect(keeper.file == nil)

        // From now on the keeper leaves every Space alone.
        keeper.spaceChanged()
        #expect(desktop.showing == [FakeDesktop.aerial])
        #expect(desktop.appliedFiles.count == 1)
    }

    @Test func oneOddReadingDuringASpaceSwitchDoesNotStopIt() throws {
        let keeper = makeKeeper()
        try keeper.keep(chosen)
        clock.letThingsSettle()

        // The clock ticks just after a Space switch, before the keeper was told about it.
        desktop.showing = [FakeDesktop.aerial]
        keeper.check()
        keeper.spaceChanged()
        clock.letThingsSettle()
        keeper.check()
        keeper.check()

        #expect(keeper.file == chosen)
        #expect(desktop.showing == [chosen])
    }

    /// Seen on a real Mac: macOS applied a change about two seconds after being asked.
    /// Until then the screen still reports the old picture. The keeper must not read
    /// that as "the user changed it somewhere else", or it would quit for no reason.
    @Test func doesNotJudgeWhileItsOwnChangeIsStillLanding() throws {
        let keeper = makeKeeper()
        try keeper.keep(chosen)

        // macOS has accepted the request but still reports the old picture.
        desktop.showing = [FakeDesktop.aerial]
        keeper.check()
        keeper.check()
        keeper.check()
        #expect(keeper.file == chosen)

        // The same applies after the keeper sets the wallpaper on a newly visited Space.
        clock.letThingsSettle()
        desktop.showing = [other]
        keeper.spaceChanged()
        desktop.showing = [other]
        keeper.check()
        keeper.check()
        #expect(keeper.file == chosen)

        // Once the quiet period is over, a different picture does count again.
        clock.letThingsSettle()
        keeper.check()
        keeper.check()
        #expect(keeper.file == nil)
    }

    @Test func anUnknownReadingIsNotTreatedAsAChange() throws {
        let keeper = makeKeeper()
        try keeper.keep(chosen)
        clock.letThingsSettle()

        desktop.showing = [nil]
        keeper.check()
        keeper.check()
        keeper.check()

        #expect(keeper.file == chosen)
    }

    @Test func settingANewWallpaperStartsItAgain() throws {
        let keeper = makeKeeper()
        try keeper.keep(chosen)
        clock.letThingsSettle()
        desktop.showing = [other]
        keeper.check()
        keeper.check()
        #expect(keeper.file == nil)

        let second = folder.appending(path: "second.png")
        try makePNG().write(to: second)
        try keeper.keep(second)
        desktop.showing = [other]
        keeper.spaceChanged()

        #expect(desktop.showing == [second])
    }

    // MARK: - After a relaunch

    @Test func carriesOnAfterARelaunchIfTheWallpaperIsStillThere() throws {
        try makeKeeper().keep(chosen)

        let relaunched = makeKeeper()
        relaunched.resumeIfPossible()
        desktop.showing = [FakeDesktop.aerial]
        relaunched.spaceChanged()

        #expect(relaunched.file == chosen)
        #expect(desktop.showing == [chosen])
    }

    @Test func doesNotCarryOnIfTheWallpaperWasChangedWhileTheAppWasClosed() throws {
        try makeKeeper().keep(chosen)
        desktop.showing = [other]

        let relaunched = makeKeeper()
        relaunched.resumeIfPossible()
        relaunched.spaceChanged()

        #expect(relaunched.file == nil)
        #expect(desktop.showing == [other])
        #expect(defaults.string(forKey: "keptWallpaperPath") == nil)
    }

    @Test func doesNotCarryOnIfTheFileIsGone() throws {
        try makeKeeper().keep(chosen)
        try FileManager.default.removeItem(at: chosen)

        let relaunched = makeKeeper()
        relaunched.resumeIfPossible()

        #expect(relaunched.file == nil)
    }
}
