import AppKit
import SwiftUI
import LCARSStationSupport

@MainActor
public struct CalendarStation: Scene {
    public init() {}

    public var body: some Scene {
        StationWindow(
            .calendar,
            minimumSize: CGSize(width: 720, height: 520),
            defaultSize: CGSize(width: 960, height: 680)
        ) {
            ContentView()
        }
    }
}

public struct CalendarStationCommands: Commands {
    @FocusedValue(\.lcarsStation) private var station

    public init() {}

    public var body: some Commands {
        if station == .calendar {
            CommandGroup(replacing: .pasteboard) {
                command("Copy Stardate", .calendarAndClockCopy, "c")
                Button("Select All") { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
                    .keyboardShortcut("a")
            }
            CommandMenu("Chronometer") {
                command("Calendar", .calendarAndClockShowCalendar, "1")
                command("Clock", .calendarAndClockShowClock, "2")
                Divider()
                command("Go to Today", .calendarAndClockToday, "t")
                command("Previous Month", .calendarAndClockPrevMonth, .leftArrow)
                command("Next Month", .calendarAndClockNextMonth, .rightArrow)
                Divider()
                command("Toggle TNG / Modern", .calendarAndClockToggleMode, "m", [.command, .shift])
                command("Toggle Local / UTC", .calendarAndClockToggleUTC, "u")
            }
        }
    }

    private func command(
        _ title: String,
        _ action: Notification.Name,
        _ key: KeyEquivalent,
        _ modifiers: EventModifiers = .command
    ) -> some View {
        Button(title) { NotificationCenter.default.post(name: action, object: nil) }
            .keyboardShortcut(key, modifiers: modifiers)
    }
}
