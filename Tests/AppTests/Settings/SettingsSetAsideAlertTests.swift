import AppKit
import Foundation
import Testing
@testable import Comux

@Suite("Unreadable settings are told on screen")
@MainActor
struct SettingsSetAsideAlertTests {
    @Test("It says what changes, that nothing is erased, and offers the file")
    func content() {
        let alert = SettingsSetAsideAlert.make()
        #expect(alert.messageText == "Settings could not be read")
        #expect(alert.informativeText.contains("default settings"))
        #expect(alert.informativeText.contains("nothing is deleted"))
        #expect(alert.buttons.map(\.title) == ["OK", "Show File"])
        #expect(!alert.window.preventsApplicationTerminationWhenModal, "a logout must not wait for the click")
        #expect(SettingsSetAsideAlert.showsFile(.alertSecondButtonReturn))
        #expect(!SettingsSetAsideAlert.showsFile(.alertFirstButtonReturn))
    }

    @Test("The app listens before it writes its first setting")
    func appListens() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources/App/ComuxApp.swift")
        let launch = try String(contentsOf: app, encoding: .utf8)
        let listens = try #require(launch.range(of: "SettingsSetAsideAlert.watch()"))
        let writes = try #require(launch.range(of: "seedClaudeAccountsIfNeeded(\n"))
        #expect(listens.lowerBound < writes.lowerBound)
    }
}
