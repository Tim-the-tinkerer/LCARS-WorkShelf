import AppKit
import SwiftUI
import LCARSStationSupport

@MainActor
public struct TerminalStation: Scene {
    public init() {}

    public var body: some Scene {
        StationWindow(
            .terminal,
            minimumSize: CGSize(width: 720, height: 480),
            defaultSize: CGSize(width: 1100, height: 720)
        ) {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
    }
}

public struct TerminalStationCommands: Commands {
    @FocusedValue(\.lcarsStation) private var station

    public init() {}

    public var body: some Commands {
        if station == .terminal {
            CommandGroup(replacing: .saveItem) {
                command("Close Tab", .closeTab, "w")
                Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
            }
            CommandMenu("Terminal") {
                command("New Tab", .newTab, "t")
                command("Restart Session", .restart, "r")
                Divider()
                command("Next Tab", .nextTab, "]")
                command("Previous Tab", .prevTab, "[")
                Divider()
                command("Profiles…", .showProfiles, "p", [.command, .shift])
                command("Larger Font", .fontPlus, "=")
                command("Smaller Font", .fontMinus, "-")
                Divider()
                command("Settings…", .showSettings, ",")
            }
        }
    }

    private func command(
        _ title: String,
        _ action: LCARSTerminalAction,
        _ key: KeyEquivalent,
        _ modifiers: EventModifiers = .command
    ) -> some View {
        Button(title) { LCARSTerminalActionCenter.post(action) }
            .keyboardShortcut(key, modifiers: modifiers)
    }
}
