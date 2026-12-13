import Foundation

public struct StardatePreferences {
    private let defaults: UserDefaults
    private let modeKey: String
    private let utcKey: String
    private let legacyModeKeys: [String]
    private let legacyUTCKeys: [String]

    public init(
        defaults: UserDefaults, modeKey: String, utcKey: String,
        legacyModeKeys: [String] = [], legacyUTCKeys: [String] = []
    ) {
        self.defaults = defaults
        self.modeKey = modeKey
        self.utcKey = utcKey
        self.legacyModeKeys = legacyModeKeys
        self.legacyUTCKeys = legacyUTCKeys
    }

    public var mode: StardateMode {
        get {
            if let raw = defaults.string(forKey: modeKey), let mode = StardateMode(rawValue: raw) {
                return mode
            }
            for key in legacyModeKeys {
                if let raw = defaults.string(forKey: key), let mode = StardateMode(rawValue: raw) {
                    defaults.set(mode.rawValue, forKey: modeKey)
                    return mode
                }
            }
            return .tng
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: modeKey) }
    }

    public var useUTC: Bool {
        get {
            if defaults.object(forKey: utcKey) != nil {
                return defaults.bool(forKey: utcKey)
            }
            for key in legacyUTCKeys where defaults.object(forKey: key) != nil {
                let value = defaults.bool(forKey: key)
                defaults.set(value, forKey: utcKey)
                return value
            }
            return false
        }
        nonmutating set { defaults.set(newValue, forKey: utcKey) }
    }
}
