import AppKit
import Testing
@testable import Repaper

@MainActor
struct SmokeTests {
    @Test func appKnowsItIsUnderTest() {
        #expect(Bundle.main.bundleIdentifier == "io.github.akshat9910.Repaper")
        #expect(AppEnvironment.isRunningTests)
    }

    /// A menu-bar-only app shows no menus, but Cmd+V in a text field only works if an
    /// Edit menu exists behind the scenes. Pasting the Unsplash key depends on this.
    @Test func hiddenEditMenuExistsSoPasteWorks() {
        let titles = NSApp.mainMenu?.items.map(\.title) ?? []
        #expect(titles.contains("Edit"))
    }
}
