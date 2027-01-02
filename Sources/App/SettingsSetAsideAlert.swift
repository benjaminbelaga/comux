import AppKit
import Infrastructure

/// Says, once, that the settings could not be read: `JSONSettingsStore` has put
/// their file aside and started again from the defaults, so a tool that was
/// switched off may be back on.
@MainActor
enum SettingsSetAsideAlert {
    static func watch(_ store: JSONSettingsStore = .shared) {
        store.whenSetAside { file in
            // From the run loop: from a task or the main queue, the whole app
            // would stop until the click.
            RunLoop.main.perform { MainActor.assumeIsolated { present(file) } }
        }
    }

    static func make() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Settings could not be read"
        alert.informativeText = "Comux starts again from the default settings, so a tool you switched off may be back on. The old file is set aside, nothing is deleted."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Show File")
        // Left unanswered, it must not hold back a logout or a restart.
        alert.window.preventsApplicationTerminationWhenModal = false
        return alert
    }

    static func showsFile(_ answer: NSApplication.ModalResponse) -> Bool {
        answer == .alertSecondButtonReturn
    }

    private static func present(_ file: URL) {
        NSApplication.shared.activate(ignoringOtherApps: true)
        if showsFile(make().runModal()) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }
}
