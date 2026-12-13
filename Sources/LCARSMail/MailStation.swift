import AppKit
import SwiftUI
import LCARSStationSupport

@MainActor
public struct MailStation: Scene {
    // Reopening the window keeps in-flight sync and the current mailbox selection.
    static let mailbox = MailStore()

    public init() {}

    public var body: some Scene {
        StationWindow(
            .mail,
            minimumSize: CGSize(width: 900, height: 560),
            defaultSize: CGSize(width: 1280, height: 800)
        ) {
            ContentView()
        }
    }

    public static func runRequestedDiagnostics() {
        if CommandLine.arguments.contains("--debug-fetch") {
            MailDebug.runAndExit()
        }
    }
}

public struct MailStationCommands: Commands {
    @FocusedValue(\.lcarsStation) private var station

    public init() {}

    public var body: some Commands {
        if station == .mail {
            CommandMenu("Mail") {
                command("New Transmission", .compose, "n")
                command("New Personnel", .newContact, "n", [.command, .shift])
                command("Reply", .reply, "r")
                command("Reply All", .replyAll, "r", [.command, .shift])
                command("Relay / Forward", .forward, "j")
                Divider()
                command("Synchronize", .sync, "l")
                Divider()
                command("Purge Transmission", .delete, .delete)
                command("Move to Folder…", .moveToFolder, "m", [.command, .shift])
                command("Move to Spam", .moveToSpam, "j", [.command, .option])
                command("Purge All in Sector", .deleteAll, .delete, [.command, .shift])
                Divider()
                command("Empty Trash", .emptyTrash, .delete, [.command, .option])
                command("Empty Spam", .emptySpam, .delete, [.command, .option, .shift])
                Divider()
                command("Import macOS Contacts", .importMacOS, "i", [.command, .shift])
                command("Import vCard or CSV…", .importContacts, "o", [.command, .shift])
                command("Export Roster vCard…", .exportContact, "e", [.command, .shift])
                command("Store Origin in Roster", .addOrigin, "y")
                Divider()
                command("Scan Buffer", .focusSearch, "f")
                command("Toggle Read State", .toggleRead, "u", [.command, .shift])
                command("Toggle Flag", .toggleFlag, "p")
                command("Mark All Read", .markAllRead, "u", [.command, .option])
                command("Comms / Inbox", .inbox, "1")
                command("Roster", .showRoster, "2")
                Divider()
                command("Next Transmission", .nextMessage, "]")
                command("Previous Transmission", .prevMessage, "[")
                Divider()
                command("Toggle Stardate Mode", .toggleStardate, "d")
                command("Toggle UTC Clock", .toggleUTC, "u")
                Divider()
                command("Stations…", .accounts, ",")
            }
        }
    }

    private func command(
        _ title: String,
        _ action: MailAction,
        _ key: KeyEquivalent,
        _ modifiers: EventModifiers = .command
    ) -> some View {
        Button(title) { NotificationCenter.default.post(name: .lcarsMailAction, object: action.rawValue) }
            .keyboardShortcut(key, modifiers: modifiers)
    }
}
