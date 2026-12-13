import Foundation
import SwiftUI
import LCARSControls

/// User-selected alert posture until explicitly dismissed.
enum LCARSAlertPosture: String, CaseIterable, Identifiable {
    case nominal = "NOMINAL"
    case yellowAlert = "YELLOW ALERT"
    case redAlert = "RED ALERT"

    var id: String { rawValue }

    var alertMode: LCARSAlertMode {
        switch self {
        case .nominal: return .nominal
        case .yellowAlert: return .yellowAlert
        case .redAlert: return .redAlert
        }
    }

    var enterVoiceLine: String {
        switch self {
        case .nominal: return ""
        case .yellowAlert: return "Yellow alert. Stand by."
        case .redAlert: return "Red alert. All hands to battle stations."
        }
    }

    var dismissVoiceLine: String {
        "All clear. Returning to nominal operations."
    }

    var hullIntegrityLabel: String {
        switch self {
        case .nominal: return "NOMINAL — ALL SYSTEMS GO"
        case .yellowAlert: return "YELLOW ALERT — CAUTION STATIONS"
        case .redAlert: return "RED ALERT — BATTLE STATIONS"
        }
    }
}

enum LCARSEmptyStateKind: Equatable {
    case none
    case scanning
    case emptySector
    case emptyTrash
    case noMatches
    case loadFailed(String)
}

enum LCARSIdentitySettingsStore {
    private static let soundKey = "lcars.soundEnabled"
    private static let voiceKey = "lcars.voiceEnabled"

    static func loadSoundEnabled() -> Bool {
        if FileManagerPreferences.defaults.object(forKey: soundKey) == nil { return true }
        return FileManagerPreferences.defaults.bool(forKey: soundKey)
    }

    static func saveSoundEnabled(_ enabled: Bool) {
        FileManagerPreferences.defaults.set(enabled, forKey: soundKey)
    }

    static func loadVoiceEnabled() -> Bool {
        FileManagerPreferences.defaults.bool(forKey: voiceKey)
    }

    static func saveVoiceEnabled(_ enabled: Bool) {
        FileManagerPreferences.defaults.set(enabled, forKey: voiceKey)
    }
}

enum LCARSAlertResolver {
    static func effectiveMode(posture: LCARSAlertPosture, transient: LCARSAlertMode) -> LCARSAlertMode {
        let postureMode = posture.alertMode
        return postureMode.severity >= transient.severity ? postureMode : transient
    }

    static func mode(for message: String, processing: Bool) -> LCARSAlertMode {
        if processing { return .yellowAlert }

        let upper = message.uppercased()
        if upper.hasPrefix("ERROR:") { return .redAlert }
        if upper.contains("ACCESS DENIED") { return .redAlert }
        if upper.contains("DENIED") { return .redAlert }
        if upper.contains("UNAVAILABLE") { return .redAlert }

        // Routine file-task and drop outcomes — caution tint, not battle stations.
        if upper.hasPrefix("DROP:") { return .yellowAlert }
        if upper.contains(" FAILED") || upper.hasSuffix("FAILED") { return .yellowAlert }
        if upper.contains("FAILURE") { return .yellowAlert }
        return .nominal
    }

    static func shouldAnnounceVoice(
        message: String,
        mode: LCARSAlertMode,
        previousMode: LCARSAlertMode
    ) -> Bool {
        if mode == .redAlert { return true }
        if previousMode == .yellowAlert, mode == .nominal {
            let upper = message.uppercased()
            if upper.hasPrefix("SELECTED") || upper.hasPrefix("SELECTED:") { return false }
            if upper.contains("AWAITING INPUT") { return false }
            return true
        }
        return false
    }

    static func voiceText(for message: String) -> String {
        message
            .replacingOccurrences(of: "—", with: ". ")
            .replacingOccurrences(of: " - ", with: ". ")
    }
}

extension LCARS {
    static let alertYellow = LCARSColors.alertYellow
    static let alertRed = LCARSColors.alertRed
}
