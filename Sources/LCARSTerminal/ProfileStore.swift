import Foundation

@MainActor
final class ProfileStore: ObservableObject {
    private static let profilesKey = "lcars.terminal.profiles.v1"
    private static let defaultProfileKey = "lcars.terminal.defaultProfileID"

    @Published private(set) var profiles: [TerminalProfile]
    @Published var defaultProfileID: UUID {
        didSet {
            // Avoid redundant writes during init assignment of the same value.
            StationPreferences.defaults.set(defaultProfileID.uuidString, forKey: Self.defaultProfileKey)
        }
    }

    init() {
        let loaded: [TerminalProfile]
        var needsPersist = false
        if let data = StationPreferences.defaults.data(forKey: Self.profilesKey),
           let decoded = try? JSONDecoder().decode([TerminalProfile].self, from: data),
           !decoded.isEmpty {
            loaded = decoded
        } else {
            loaded = TerminalProfile.builtInDefaults()
            needsPersist = true
        }
        profiles = loaded

        if let raw = StationPreferences.defaults.string(forKey: Self.defaultProfileKey),
           let id = UUID(uuidString: raw),
           loaded.contains(where: { $0.id == id }) {
            defaultProfileID = id
        } else {
            defaultProfileID = loaded[0].id
        }

        if needsPersist {
            persistProfiles()
        }
    }

    var defaultProfile: TerminalProfile {
        profile(id: defaultProfileID) ?? profiles[0]
    }

    func profile(id: UUID) -> TerminalProfile? {
        profiles.first { $0.id == id }
    }

    func setDefaultProfile(id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        defaultProfileID = id
    }

    @discardableResult
    func addProfile(basedOn base: TerminalProfile? = nil) -> TerminalProfile {
        let source = base ?? defaultProfile
        var copy = source
        copy.id = UUID()
        copy.name = uniqueName(from: source.displayName)
        copy.isBuiltin = false
        profiles.append(copy)
        persistProfiles()
        return copy
    }

    func updateProfile(_ profile: TerminalProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        var next = profile
        let trimmed = next.name.trimmingCharacters(in: .whitespacesAndNewlines)
        next.name = trimmed.isEmpty ? "UNNAMED" : trimmed
        // Clamp font to valid range (0 = app default).
        if next.fontSize < 0 { next.fontSize = 0 }
        if next.fontSize > 28 { next.fontSize = 28 }
        if next.fontSize > 0, next.fontSize < 8 { next.fontSize = 8 }
        profiles[index] = next
        persistProfiles()
        objectWillChange.send()
    }

    @discardableResult
    func deleteProfile(id: UUID) -> UUID? {
        guard profiles.count > 1 else { return nil }
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return nil }
        profiles.remove(at: index)
        if defaultProfileID == id {
            defaultProfileID = profiles[0].id
        }
        persistProfiles()
        return defaultProfileID
    }

    func moveProfiles(from source: IndexSet, to destination: Int) {
        profiles.move(fromOffsets: source, toOffset: destination)
        persistProfiles()
    }

    func resetBuiltIns() {
        let customs = profiles.filter { !$0.isBuiltin }
        var rebuilt = TerminalProfile.builtInDefaults()
        for i in rebuilt.indices {
            if let existing = profiles.first(where: { $0.id == rebuilt[i].id }) {
                rebuilt[i] = existing
                rebuilt[i].isBuiltin = true
            }
        }
        profiles = rebuilt + customs
        if !profiles.contains(where: { $0.id == defaultProfileID }) {
            defaultProfileID = profiles[0].id
        }
        persistProfiles()
    }

    func launchConfig(for profileID: UUID?, defaultFontSize: CGFloat) -> ProfileLaunchConfig {
        let profile = profileID.flatMap { self.profile(id: $0) } ?? defaultProfile
        return ProfileLaunchConfig(profile: profile, defaultFontSize: defaultFontSize)
    }

    private func uniqueName(from base: String) -> String {
        let root = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let seed = root.isEmpty ? "Profile" : root
        var candidate = "\(seed) Copy"
        var n = 2
        while profiles.contains(where: { $0.name.caseInsensitiveCompare(candidate) == .orderedSame }) {
            candidate = "\(seed) Copy \(n)"
            n += 1
        }
        return candidate
    }

    private func persistProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            StationPreferences.defaults.set(data, forKey: Self.profilesKey)
        }
    }
}
