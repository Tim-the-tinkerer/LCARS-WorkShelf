import AppKit
import SwiftUI
import LCARSStationSupport

@MainActor
public struct NotebookStation: Scene {
    // Keep one library and one cloud file presenter across window closes.
    static let library = LibraryStore()

    public init() {}

    public var body: some Scene {
        StationWindow(
            .notebook,
            minimumSize: CGSize(width: 780, height: 520),
            defaultSize: CGSize(width: 1180, height: 760)
        ) {
            ContentView()
        }
    }
}

public struct NotebookStationCommands: Commands {
    @FocusedValue(\.lcarsStation) private var station

    public init() {}

    public var body: some Commands {
        if station == .notebook {
            CommandMenu("Notebook") {
                command("New Log", .newNote, "n")
                command("New Pad", .newNotebook, "n", [.command, .shift])
                command("Duplicate Record", .duplicate, "d")
                Divider()
                command("Receive Markdown…", .importFile, "o")
                command("Receive Messages…", .importMessages, "o", [.command, .shift])
                command("Transmit Markdown…", .export, "e")
                command("Transmit HTML…", .exportHTML, "e", [.command, .shift])
                command("Transmit Visible as HTML…", .exportVisibleHTML, "e", [.command, .shift, .option])
                command("Attach Visual…", .attachImage, "i")
                command("Record Audio Log", .recordAudio, "r")
                command("Receive Audio Log…", .attachAudio, "r", [.command, .shift])
                command("Show Library in iCloud Drive", .revealLibrary, "l", [.command, .shift])
                command("Reclaim Storage…", .reclaimStorage, "r", [.command, .option])
                Divider()
                command("Purge Record…", .deleteNote, .delete)
                Divider()
                command("Find in Library", .focusSearch, "f")
                command("Pin / Unpin", .togglePin, "p")
                command("Compose", .compose, "1")
                command("View", .view, "2")
                Divider()
                command("Larger Type", .fontPlus, "=")
                command("Smaller Type", .fontMinus, "-")
                Divider()
                command("Next Record", .nextNote, "]")
                command("Previous Record", .prevNote, "[")
                Divider()
                command("Toggle Stardate Mode", .toggleStardateMode, "d")
                command("Toggle UTC Clock", .toggleUTC, "u")
            }
        }
    }

    private func command(
        _ title: String,
        _ action: LCARSNotebookAction,
        _ key: KeyEquivalent,
        _ modifiers: EventModifiers = .command
    ) -> some View {
        Button(title) { NotificationCenter.default.post(name: .lcarsNotebookAction, object: action.rawValue) }
            .keyboardShortcut(key, modifiers: modifiers)
    }
}
