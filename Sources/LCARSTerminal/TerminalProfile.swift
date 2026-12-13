import Foundation
import SwiftUI

/// A named launch configuration for new terminal sessions.
struct TerminalProfile: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String
    /// Empty string means use `$SHELL`.
    var shellPath: String
    var loginShell: Bool
    /// Empty = home directory. Supports `~` prefix.
    var workingDirectory: String
    /// `0` means use the app-wide default font size.
    var fontSize: Double
    /// Sent to the shell after launch (with trailing newline if missing).
    var startupCommand: String
    /// Extra environment as `KEY=value` lines.
    var environmentText: String
    /// Index into `LCARS.sidebarColors` for tab chrome.
    var colorIndex: Int
    /// Built-in seed profiles can be edited but not deleted while they remain the only profile.
    var isBuiltin: Bool

    init(
        id: UUID = UUID(),
        name: String,
        shellPath: String = "",
        loginShell: Bool = true,
        workingDirectory: String = "",
        fontSize: Double = 0,
        startupCommand: String = "",
        environmentText: String = "",
        colorIndex: Int = 0,
        isBuiltin: Bool = false
    ) {
        self.id = id
        self.name = name
        self.shellPath = shellPath
        self.loginShell = loginShell
        self.workingDirectory = workingDirectory
        self.fontSize = fontSize
        self.startupCommand = startupCommand
        self.environmentText = environmentText
        self.colorIndex = colorIndex
        self.isBuiltin = isBuiltin
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "UNNAMED" : trimmed
    }

    var shortLabel: String {
        displayName.uppercased()
    }

    var resolvedShell: String {
        let trimmed = shellPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    }

    var resolvedWorkingDirectory: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var path = workingDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.isEmpty { return home }
        if path == "~" { return home }
        if path.hasPrefix("~/") {
            path = home.path + String(path.dropFirst(1))
        } else if path.hasPrefix("~") {
            // Unsupported ~otheruser form — fall back to home rather than a bad path.
            return home
        }
        // Expand relative paths against home for convenience.
        if !path.hasPrefix("/") {
            path = home.appendingPathComponent(path).path
        }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
            return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        }
        return home
    }

    func resolvedFontSize(default defaultSize: CGFloat) -> CGFloat {
        fontSize > 0 ? CGFloat(fontSize) : defaultSize
    }

    var accentColor: Color {
        let colors = LCARS.sidebarColors
        let index = ((colorIndex % colors.count) + colors.count) % colors.count
        return colors[index]
    }

    var environmentEntries: [String: String] {
        var result: [String: String] = [:]
        for line in environmentText.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
            let value = String(trimmed[trimmed.index(after: eq)...])
            guard !key.isEmpty else { continue }
            result[key] = value
        }
        return result
    }

    var normalizedStartupCommand: String? {
        var cmd = startupCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return nil }
        if !cmd.hasSuffix("\n") { cmd += "\n" }
        return cmd
    }

    // MARK: - Built-in seeds

    static let defaultProfileID = UUID(uuidString: "A1000001-0000-4000-8000-000000000001")!
    static let bashProfileID = UUID(uuidString: "A1000001-0000-4000-8000-000000000002")!
    static let cleanProfileID = UUID(uuidString: "A1000001-0000-4000-8000-000000000003")!
    static let pythonProfileID = UUID(uuidString: "A1000001-0000-4000-8000-000000000004")!

    static func builtInDefaults() -> [TerminalProfile] {
        [
            TerminalProfile(
                id: defaultProfileID,
                name: "Default",
                shellPath: "",
                loginShell: true,
                workingDirectory: "",
                fontSize: 0,
                startupCommand: "",
                environmentText: "",
                colorIndex: 0,
                isBuiltin: true
            ),
            TerminalProfile(
                id: bashProfileID,
                name: "Bash",
                shellPath: "/bin/bash",
                loginShell: true,
                workingDirectory: "",
                fontSize: 0,
                startupCommand: "",
                environmentText: "",
                colorIndex: 4,
                isBuiltin: true
            ),
            TerminalProfile(
                id: cleanProfileID,
                name: "Clean",
                shellPath: "",
                loginShell: false,
                workingDirectory: "",
                fontSize: 0,
                startupCommand: "",
                environmentText: "",
                colorIndex: 7,
                isBuiltin: true
            ),
            TerminalProfile(
                id: pythonProfileID,
                name: "Python",
                shellPath: "",
                loginShell: true,
                workingDirectory: "",
                fontSize: 0,
                startupCommand: "python3",
                environmentText: "",
                colorIndex: 8,
                isBuiltin: true
            ),
        ]
    }
}

/// Snapshot used to launch a session so mid-flight profile edits don't mutate a running tab until restart.
struct ProfileLaunchConfig: Equatable {
    var profileID: UUID
    var profileName: String
    var shellPath: String
    var loginShell: Bool
    var workingDirectory: URL
    var fontSize: CGFloat
    var startupCommand: String
    var environment: [String: String]
    var colorIndex: Int

    init(profile: TerminalProfile, defaultFontSize: CGFloat) {
        profileID = profile.id
        profileName = profile.displayName
        shellPath = profile.resolvedShell
        loginShell = profile.loginShell
        workingDirectory = profile.resolvedWorkingDirectory
        fontSize = profile.resolvedFontSize(default: defaultFontSize)
        startupCommand = profile.normalizedStartupCommand ?? ""
        environment = profile.environmentEntries
        colorIndex = profile.colorIndex
    }

    var accentColor: Color {
        let colors = LCARS.sidebarColors
        let index = ((colorIndex % colors.count) + colors.count) % colors.count
        return colors[index]
    }
}
