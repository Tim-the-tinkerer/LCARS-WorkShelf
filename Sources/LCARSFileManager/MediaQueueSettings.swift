import Foundation

enum MediaQueueRepeatMode: String, CaseIterable, Equatable {
    case off
    case all
    case one

    var label: String {
        switch self {
        case .off: return "REPEAT"
        case .all: return "REPEAT ALL"
        case .one: return "REPEAT 1"
        }
    }

    func next() -> MediaQueueRepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

enum MediaQueueSettingsStore {
    private static let autoAdvanceKey = "lcars.mediaQueueAutoAdvance"
    private static let shuffleKey = "lcars.mediaQueueShuffle"
    private static let repeatModeKey = "lcars.mediaQueueRepeatMode"

    static func loadAutoAdvance() -> Bool {
        if FileManagerPreferences.defaults.object(forKey: autoAdvanceKey) == nil {
            return true
        }
        return FileManagerPreferences.defaults.bool(forKey: autoAdvanceKey)
    }

    static func saveAutoAdvance(_ enabled: Bool) {
        FileManagerPreferences.defaults.set(enabled, forKey: autoAdvanceKey)
    }

    static func loadShuffleEnabled() -> Bool {
        FileManagerPreferences.defaults.bool(forKey: shuffleKey)
    }

    static func saveShuffleEnabled(_ enabled: Bool) {
        FileManagerPreferences.defaults.set(enabled, forKey: shuffleKey)
    }

    static func loadRepeatMode() -> MediaQueueRepeatMode {
        guard let raw = FileManagerPreferences.defaults.string(forKey: repeatModeKey),
              let mode = MediaQueueRepeatMode(rawValue: raw) else {
            return .off
        }
        return mode
    }

    static func saveRepeatMode(_ mode: MediaQueueRepeatMode) {
        FileManagerPreferences.defaults.set(mode.rawValue, forKey: repeatModeKey)
    }
}