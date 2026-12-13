import AppKit
import SwiftUI
import LCARSStationSupport

@MainActor
public struct CalculatorStation: Scene {
    public init() {}

    public var body: some Scene {
        StationWindow(
            .calculator,
            minimumSize: CGSize(width: 640, height: 480),
            defaultSize: CGSize(width: 980, height: 660)
        ) {
            ContentView()
        }
    }
}

public struct CalculatorStationCommands: Commands {
    @FocusedValue(\.lcarsStation) private var station

    public init() {}

    public var body: some Commands {
        if station == .calculator {
            CommandGroup(replacing: .pasteboard) {
                command("Copy Result", .lcarsCalcCopy, "c")
                command("Paste Number", .lcarsCalcPaste, "v")
            }
            CommandMenu("Calculator") {
                command("All Clear", .lcarsCalcClear, "k")
                Divider()
                command("Toggle Scientific", .lcarsCalcToggleScientific, "s")
                command("Toggle Degrees / Radians", .lcarsCalcToggleAngle, "d")
                command("Toggle Computation Log", .lcarsCalcToggleHistory, "l")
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
