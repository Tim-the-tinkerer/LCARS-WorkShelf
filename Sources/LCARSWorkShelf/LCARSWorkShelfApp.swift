import SwiftUI
import LCARSStationSupport
import LCARSFileManager
import LCARSNotebook
import LCARSTerminal
import LCARSCalendarAndClock
import LCARSCalculator
import LCARSMail

@main
@MainActor
struct LCARSWorkShelfApp: App {
    @NSApplicationDelegateAdaptor(FileManagerApplicationDelegate.self) private var appDelegate
    @StateObject private var fileManager = FileManagerStationSession()

    init() {
        MailStation.runRequestedDiagnostics()
    }

    var body: some Scene {
        Group {
            Window(StationID.workShelf.title, id: StationID.workShelf.rawValue) {
                WorkShelfView(fileManager: fileManager)
                    .preferredColorScheme(.dark)
            }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 1180, height: 760)
            .windowResizability(.contentMinSize)

            FileManagerStation(session: fileManager)
            NotebookStation()
            TerminalStation()
            CalendarStation()
            CalculatorStation()
            MailStation()
        }
        .commands {
            StationLauncherCommands()
            FileManagerStationCommands()
            NotebookStationCommands()
            TerminalStationCommands()
            CalendarStationCommands()
            CalculatorStationCommands()
            MailStationCommands()
        }
    }
}

private struct StationLauncherCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Station") {
            launcher(.workShelf, label: "WorkShelf", key: "0")
            Divider()
            launcher(.fileManager, label: "File Manager", key: "1")
            launcher(.notebook, label: "Notebook", key: "2")
            launcher(.terminal, label: "Terminal", key: "3")
            launcher(.calendar, label: "Calendar and Clock", key: "4")
            launcher(.calculator, label: "Calculator", key: "5")
            launcher(.mail, label: "Mail", key: "6")
        }
    }

    private func launcher(_ station: StationID, label: String, key: KeyEquivalent) -> some View {
        Button(label) { openWindow(id: station.rawValue) }
            .keyboardShortcut(key, modifiers: [.command, .option])
    }
}
