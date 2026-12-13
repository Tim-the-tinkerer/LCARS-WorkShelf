import SwiftUI

public enum LCARSAlertMode: String, CaseIterable, Identifiable, Sendable {
    case nominal = "NOMINAL"
    case yellowAlert = "YELLOW ALERT"
    case redAlert = "RED ALERT"

    public var id: String { rawValue }
    public var statusPillLabel: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .nominal: return "NOMINAL"
        case .yellowAlert: return "YELLOW"
        case .redAlert: return "RED"
        }
    }

    public var severity: Int {
        switch self {
        case .nominal: return 0
        case .yellowAlert: return 1
        case .redAlert: return 2
        }
    }

    public var headerBadgeColor: Color {
        switch self {
        case .nominal: LCARSColors.orange
        case .yellowAlert: LCARSColors.alertYellow
        case .redAlert: LCARSColors.alertRed
        }
    }

    public var pathBarColor: Color {
        switch self {
        case .nominal: LCARSColors.amber
        case .yellowAlert: Color(red: 1.0, green: 0.85, blue: 0.25)
        case .redAlert: LCARSColors.salmon
        }
    }

    public var statusPillColor: Color {
        switch self {
        case .nominal: LCARSColors.purple
        case .yellowAlert: LCARSColors.alertYellow
        case .redAlert: LCARSColors.alertRed
        }
    }

    public var footerBarColor: Color {
        switch self {
        case .nominal: LCARSColors.salmon
        case .yellowAlert: Color(red: 1.0, green: 0.75, blue: 0.35)
        case .redAlert: LCARSColors.red
        }
    }

    public var chromeTint: Color {
        switch self {
        case .nominal: .clear
        case .yellowAlert: LCARSColors.alertYellow.opacity(0.10)
        case .redAlert: LCARSColors.alertRed.opacity(0.16)
        }
    }
}

/// Common palette for a station's own effective alert mode.
public struct LCARSPalette: Equatable {
    public let primary: Color
    public let secondary: Color
    public let highlight: Color
    public let data: Color
    public var activeBorder: Color { primary }
    public var listHeader: Color { primary }

    public static let nominal = LCARSPalette(
        primary: LCARSColors.orange,
        secondary: LCARSColors.amber,
        highlight: LCARSColors.peach,
        data: LCARSColors.cyan
    )

    public static let yellow = LCARSPalette(
        primary: LCARSColors.alertYellow,
        secondary: Color(red: 1.0, green: 0.88, blue: 0.28),
        highlight: Color(red: 1.0, green: 0.92, blue: 0.55),
        data: Color(red: 0.75, green: 0.9, blue: 1.0)
    )

    public static let red = LCARSPalette(
        primary: LCARSColors.alertRed,
        secondary: LCARSColors.salmon,
        highlight: Color(red: 1.0, green: 0.72, blue: 0.62),
        data: Color(red: 1.0, green: 0.55, blue: 0.5)
    )

    public static func forAlert(_ mode: LCARSAlertMode) -> LCARSPalette {
        switch mode {
        case .nominal: return .nominal
        case .yellowAlert: return .yellow
        case .redAlert: return .red
        }
    }
}

private struct LCARSPaletteKey: EnvironmentKey {
    static let defaultValue = LCARSPalette.nominal
}

public extension EnvironmentValues {
    var lcarsPalette: LCARSPalette {
        get { self[LCARSPaletteKey.self] }
        set { self[LCARSPaletteKey.self] = newValue }
    }
}
