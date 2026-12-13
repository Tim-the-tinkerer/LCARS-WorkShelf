import LCARSChronometry
import Foundation

@MainActor
final class TerminalSettings: ObservableObject {
    private static let fontSizeKey = "lcars.terminal.fontSize"
    private static let stardateModeKey = "lcars.terminal.stardateMode"
    private static let useUTCKey = "lcars.terminal.stardateUseUTC"
    private static let shipNameKey = "lcars.terminal.shipName"

    @Published var fontSize: CGFloat {
        didSet {
            let clamped = min(28, max(8, fontSize))
            if abs(clamped - fontSize) > 0.001 {
                // Assigning again re-enters didSet once with the clamped value.
                fontSize = clamped
                return
            }
            StationPreferences.defaults.set(Double(fontSize), forKey: Self.fontSizeKey)
        }
    }

    @Published var stardateMode: StardateMode {
        didSet { StationPreferences.defaults.set(stardateMode.rawValue, forKey: Self.stardateModeKey) }
    }

    @Published var useUTC: Bool {
        didSet { StationPreferences.defaults.set(useUTC, forKey: Self.useUTCKey) }
    }

    @Published var shipName: String {
        didSet { StationPreferences.defaults.set(shipName, forKey: Self.shipNameKey) }
    }

    init() {
        let defaults = StationPreferences.defaults
        let storedSize = defaults.double(forKey: Self.fontSizeKey)
        let initial = storedSize > 0 ? CGFloat(storedSize) : 12
        fontSize = min(28, max(8, initial))

        if let raw = defaults.string(forKey: Self.stardateModeKey),
           let mode = StardateMode(rawValue: raw) {
            stardateMode = mode
        } else {
            stardateMode = .tng
        }

        useUTC = defaults.bool(forKey: Self.useUTCKey)
        shipName = defaults.string(forKey: Self.shipNameKey) ?? "U.S.S. ENTERPRISE"
    }

    func increaseFont() {
        fontSize = min(28, fontSize + 1)
    }

    func decreaseFont() {
        fontSize = max(8, fontSize - 1)
    }

    func resetFont() {
        fontSize = 12
    }
}
