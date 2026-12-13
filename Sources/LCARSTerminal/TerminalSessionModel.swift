import LCARSControls
import LCARSChronometry
import AppKit
import Combine
import Foundation

struct TerminalTab: Identifiable, Equatable {
    let id: UUID
    var title: String
    var workingDirectory: URL
    var restartToken: Int
    var isAlive: Bool
    var launch: ProfileLaunchConfig
    /// When set, FONT +/- adjusts this tab only.
    var fontSizeOverride: CGFloat?

    init(
        id: UUID = UUID(),
        title: String? = nil,
        workingDirectory: URL? = nil,
        restartToken: Int = 0,
        isAlive: Bool = true,
        launch: ProfileLaunchConfig,
        fontSizeOverride: CGFloat? = nil
    ) {
        self.id = id
        self.title = title ?? launch.profileName.uppercased()
        self.workingDirectory = workingDirectory ?? launch.workingDirectory
        self.restartToken = restartToken
        self.isAlive = isAlive
        self.launch = launch
        self.fontSizeOverride = fontSizeOverride
    }

    var effectiveFontSize: CGFloat {
        fontSizeOverride ?? launch.fontSize
    }

    static func == (lhs: TerminalTab, rhs: TerminalTab) -> Bool {
        lhs.id == rhs.id
            && lhs.title == rhs.title
            && lhs.workingDirectory == rhs.workingDirectory
            && lhs.restartToken == rhs.restartToken
            && lhs.isAlive == rhs.isAlive
            && lhs.launch == rhs.launch
            && lhs.fontSizeOverride == rhs.fontSizeOverride
    }
}

@MainActor
final class TerminalSessionModel: ObservableObject {
    @Published var tabs: [TerminalTab]
    @Published var activeTabID: UUID
    @Published var alertMode: LCARSAlertMode = .nominal
    @Published var statusMessage: String = "AWAITING INPUT"
    @Published var stardateText: String = ""
    @Published var clockText: String = ""
    @Published var showSettings: Bool = false
    @Published var showProfiles: Bool = false
    /// Profile used for the next ⌘T / NEW TAB.
    @Published var selectedProfileID: UUID {
        didSet {
            StationPreferences.defaults.set(selectedProfileID.uuidString, forKey: Self.armedProfileKey)
        }
    }

    private static let armedProfileKey = "lcars.terminal.armedProfileID"

    private var actionObserver: NSObjectProtocol?
    private let settings: TerminalSettings
    private let profiles: ProfileStore
    private var sessionCounter = 1
    private let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    init(settings: TerminalSettings, profiles: ProfileStore) {
        self.settings = settings
        self.profiles = profiles

        // Restore armed profile if it still exists; otherwise use default.
        // Note: didSet does not run during init, so persist explicitly below.
        let armed: UUID
        if let raw = StationPreferences.defaults.string(forKey: Self.armedProfileKey),
           let id = UUID(uuidString: raw),
           profiles.profile(id: id) != nil {
            armed = id
        } else {
            armed = profiles.defaultProfileID
            StationPreferences.defaults.set(armed.uuidString, forKey: Self.armedProfileKey)
        }
        self.selectedProfileID = armed

        let launch = profiles.launchConfig(for: armed, defaultFontSize: settings.fontSize)
        let first = TerminalTab(title: "SESSION 01", launch: launch)
        self.tabs = [first]
        self.activeTabID = first.id
        refreshChronometers()
        actionObserver = NotificationCenter.default.addObserver(
            forName: .lcarsTerminalAction,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            Task { @MainActor in
                self.handleMenuAction(note)
            }
        }
    }

    deinit {
        if let actionObserver {
            NotificationCenter.default.removeObserver(actionObserver)
        }
    }

    var activeTab: TerminalTab? {
        tabs.first { $0.id == activeTabID }
    }

    var activeIndex: Int {
        tabs.firstIndex { $0.id == activeTabID } ?? 0
    }

    var selectedProfile: TerminalProfile {
        profiles.profile(id: selectedProfileID) ?? profiles.defaultProfile
    }

    /// Sheets suppress terminal focus steal and some global shortcuts.
    var isPresentingSheet: Bool {
        showSettings || showProfiles
    }

    func newTab(profileID: UUID? = nil, directory: URL? = nil) {
        sessionCounter += 1
        let pid = profileID ?? selectedProfileID
        var launch = profiles.launchConfig(for: pid, defaultFontSize: settings.fontSize)
        if let directory {
            launch.workingDirectory = directory
        }
        let tab = TerminalTab(
            title: String(format: "%@ %02d", launch.profileName.uppercased(), sessionCounter),
            launch: launch
        )
        tabs.append(tab)
        activeTabID = tab.id
        statusMessage = "PROFILE \(launch.profileName.uppercased()) — SESSION OPENED"
        announceNominal()
    }

    func closeActiveTab() {
        closeTab(id: activeTabID)
    }

    func closeTab(id: UUID) {
        guard tabs.count > 1 else {
            restartTab(id: id)
            statusMessage = "SESSION RESTARTED"
            return
        }
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index)
        if activeTabID == id {
            let next = min(index, tabs.count - 1)
            activeTabID = tabs[next].id
        }
        statusMessage = "SESSION CLOSED"
    }

    func selectTab(id: UUID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        activeTabID = id
        statusMessage = "SESSION ACTIVE"
    }

    func selectNextTab() {
        guard !tabs.isEmpty else { return }
        let next = (activeIndex + 1) % tabs.count
        activeTabID = tabs[next].id
    }

    func selectPreviousTab() {
        guard !tabs.isEmpty else { return }
        let prev = (activeIndex - 1 + tabs.count) % tabs.count
        activeTabID = tabs[prev].id
    }

    func restartActiveTab() {
        restartTab(id: activeTabID)
        statusMessage = "SESSION RESTARTED"
        announceNominal()
    }

    func restartTab(id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let profileID = tabs[index].launch.profileID
        let refreshed = profiles.launchConfig(for: profileID, defaultFontSize: settings.fontSize)
        // Keep the tab's navigated cwd so restart is non-destructive.
        let cwd = tabs[index].workingDirectory
        var launch = refreshed
        launch.workingDirectory = cwd
        tabs[index].launch = launch
        tabs[index].restartToken += 1
        tabs[index].isAlive = true
        tabs[index].fontSizeOverride = nil
    }

    func restartTab(id: UUID, withProfile profileID: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let launch = profiles.launchConfig(for: profileID, defaultFontSize: settings.fontSize)
        tabs[index].launch = launch
        tabs[index].workingDirectory = launch.workingDirectory
        tabs[index].title = launch.profileName.uppercased()
        tabs[index].restartToken += 1
        tabs[index].isAlive = true
        tabs[index].fontSizeOverride = nil
        statusMessage = "PROFILE \(launch.profileName.uppercased()) — RESTARTED"
        announceNominal()
    }

    func markTabDead(id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        // Ignore late exit callbacks if this tab was already restarted.
        // (Host coordinator also suppresses intentional restarts.)
        tabs[index].isAlive = false
        if id == activeTabID {
            statusMessage = "SHELL EXITED — RESTART TO CONTINUE"
            if alertMode == .nominal {
                alertMode = .yellowAlert
            }
        }
    }

    func updateTabTitle(id: UUID, title: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        var cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        if cleaned.contains("/"), cleaned.count > 24 {
            cleaned = (cleaned as NSString).lastPathComponent
        }
        if cleaned.count > 28 {
            cleaned = String(cleaned.prefix(28))
        }
        let next = cleaned.uppercased()
        guard tabs[index].title != next else { return }
        tabs[index].title = next
    }

    func updateWorkingDirectory(id: UUID, path: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let resolved = Self.resolveDirectoryPath(path)
        guard !resolved.isEmpty else { return }
        let url = URL(fileURLWithPath: resolved, isDirectory: true)
        guard tabs[index].workingDirectory.standardizedFileURL != url.standardizedFileURL else { return }
        tabs[index].workingDirectory = url
    }

    func increaseFontForActiveTab() {
        guard let index = tabs.firstIndex(where: { $0.id == activeTabID }) else {
            settings.increaseFont()
            return
        }
        let current = tabs[index].effectiveFontSize
        tabs[index].fontSizeOverride = min(28, current + 1)
    }

    func decreaseFontForActiveTab() {
        guard let index = tabs.firstIndex(where: { $0.id == activeTabID }) else {
            settings.decreaseFont()
            return
        }
        let current = tabs[index].effectiveFontSize
        tabs[index].fontSizeOverride = max(8, current - 1)
    }

    func resetFontForActiveTab() {
        guard let index = tabs.firstIndex(where: { $0.id == activeTabID }) else {
            settings.resetFont()
            return
        }
        tabs[index].fontSizeOverride = nil
    }

    /// Keep armed profile valid after library mutations.
    func reconcileProfiles() {
        if profiles.profile(id: selectedProfileID) == nil {
            selectedProfileID = profiles.defaultProfileID
        }
    }

    /// Handles plain paths and OSC 7 `file://` URLs from shells.
    private static func resolveDirectoryPath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("file:") {
            if let url = URL(string: trimmed), url.isFileURL {
                return url.path
            }
            // file://hostname/path → strip host
            if let range = trimmed.range(of: "file://") {
                var rest = String(trimmed[range.upperBound...])
                if rest.first != "/" {
                    if let slash = rest.firstIndex(of: "/") {
                        rest = String(rest[slash...])
                    }
                }
                return rest.removingPercentEncoding ?? rest
            }
        }
        if trimmed == "~" {
            return NSHomeDirectory()
        }
        if trimmed.hasPrefix("~/") {
            return NSHomeDirectory() + String(trimmed.dropFirst(1))
        }
        return trimmed
    }

    func cycleAlertMode() {
        switch alertMode {
        case .nominal: alertMode = .yellowAlert
        case .yellowAlert: alertMode = .redAlert
        case .redAlert: alertMode = .nominal
        }
        statusMessage = alertMode.statusPillLabel
    }

    func setAlertMode(_ mode: LCARSAlertMode) {
        alertMode = mode
        statusMessage = mode.statusPillLabel
    }

    func announceNominal() {
        if alertMode != .redAlert {
            alertMode = .nominal
        }
    }

    var pathDisplay: String {
        guard let tab = activeTab else { return "~" }
        let path = tab.workingDirectory.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if path == home {
            return "~"
        }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    var activeProfileLabel: String {
        activeTab?.launch.profileName.uppercased() ?? selectedProfile.shortLabel
    }

    func refreshChronometers(at now: Date = Date()) {
        stardateText = Stardate.terminalReadout(mode: settings.stardateMode, from: now, useUTC: settings.useUTC)
        clockFormatter.timeZone = settings.useUTC
            ? TimeZone(secondsFromGMT: 0)
            : .current
        clockText = clockFormatter.string(from: now)
    }

    private func handleMenuAction(_ note: Notification) {
        guard let action = note.userInfo?[LCARSTerminalAction.userInfoKey] as? LCARSTerminalAction else {
            return
        }
        // Don't mutate sessions while modal editors own the UI, except for sheet toggles.
        switch action {
        case .showSettings:
            showSettings = true
        case .showProfiles:
            showProfiles = true
        case .newTab where !isPresentingSheet:
            newTab()
        case .closeTab where !isPresentingSheet:
            closeActiveTab()
        case .restart where !isPresentingSheet:
            restartActiveTab()
        case .nextTab where !isPresentingSheet:
            selectNextTab()
        case .prevTab where !isPresentingSheet:
            selectPreviousTab()
        case .fontPlus where !isPresentingSheet:
            increaseFontForActiveTab()
        case .fontMinus where !isPresentingSheet:
            decreaseFontForActiveTab()
        default:
            break
        }
    }
}

// MARK: - Menu / keyboard action routing

enum LCARSTerminalAction: String {
    case newTab
    case closeTab
    case restart
    case nextTab
    case prevTab
    case fontPlus
    case fontMinus
    case showSettings
    case showProfiles

    static let userInfoKey = "action"
}

extension Notification.Name {
    static let lcarsTerminalAction = Notification.Name("com.lcars.terminal.action")
}

enum LCARSTerminalActionCenter {
    static func post(_ action: LCARSTerminalAction) {
        NotificationCenter.default.post(
            name: .lcarsTerminalAction,
            object: nil,
            userInfo: [LCARSTerminalAction.userInfoKey: action]
        )
    }
}
