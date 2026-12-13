import LCARSChronometry
import SwiftUI

public struct LCARSStardateModeControl: View {
    let label: String
    let mode: StardateMode
    let onSelect: (StardateMode) -> Void

    public init(label: String = "STARDATE", mode: StardateMode, onSelect: @escaping (StardateMode) -> Void) {
        self.label = label
        self.mode = mode
        self.onSelect = onSelect
    }

    public var body: some View {
        LCARSSegmentControl(
            label: label,
            options: StardateMode.allCases.map(\.rawValue),
            selection: mode.rawValue,
            activeColor: LCARSColors.blue,
            inactiveColor: LCARSColors.peach
        ) { label in
            if let mode = StardateMode(rawValue: label) {
                onSelect(mode)
            }
        }
    }
}

public struct LCARSChronometerControl: View {
    let label: String
    let useUTC: Bool
    let onSelect: (Bool) -> Void

    public init(label: String = "CHRONOMETER", useUTC: Bool, onSelect: @escaping (Bool) -> Void) {
        self.label = label
        self.useUTC = useUTC
        self.onSelect = onSelect
    }

    public var body: some View {
        LCARSSegmentControl(
            label: label,
            options: ["LOCAL", "UTC"],
            selection: useUTC ? "UTC" : "LOCAL",
            activeColor: LCARSColors.cyan,
            inactiveColor: LCARSColors.lavender
        ) { label in
            onSelect(label == "UTC")
        }
    }
}
