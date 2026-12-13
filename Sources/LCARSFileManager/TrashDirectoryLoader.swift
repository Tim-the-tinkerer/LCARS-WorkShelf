import AppKit
import Foundation

struct FinderAutomationStatus: Equatable {
    let isAuthorized: Bool
    let statusLabel: String
    let detail: String?

    static let authorized = FinderAutomationStatus(
        isAuthorized: true,
        statusLabel: "AUTHORIZED",
        detail: "Finder automation online"
    )
}

enum TrashDirectoryError: LocalizedError {
    case scriptUnavailable
    case finderError(String)

    var errorDescription: String? {
        switch self {
        case .scriptUnavailable:
            return "Unable to access Trash"
        case .finderError(let message):
            return message
        }
    }
}

/// Lists Trash via Finder — macOS blocks direct `contentsOfDirectory` on `~/.Trash`
/// and Trash can span multiple locations (local, iCloud Drive, volume trashes).
enum TrashDirectoryLoader {
    static func automationStatus() -> FinderAutomationStatus {
        guard let script = NSAppleScript(source: "tell application \"Finder\" to return name") else {
            return FinderAutomationStatus(
                isAuthorized: false,
                statusLabel: "UNAVAILABLE",
                detail: "AppleScript unavailable"
            )
        }

        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if error == nil, result.stringValue != nil {
            return .authorized
        }

        let code = error?[NSAppleScript.errorNumber] as? Int ?? 0
        let message = (error?[NSAppleScript.errorMessage] as? String) ?? "Finder automation failed"
        if code == -1743 {
            return FinderAutomationStatus(
                isAuthorized: false,
                statusLabel: "DENIED",
                detail: "Enable LCARS File Manager under System Settings → Privacy & Security → Automation"
            )
        }

        return FinderAutomationStatus(
            isAuthorized: false,
            statusLabel: "OFFLINE",
            detail: message
        )
    }

    static func entries() -> [FileEntry] {
        paths().compactMap(entry(for:))
    }

    static func itemCount() -> Int {
        guard let script = NSAppleScript(source: countScript) else { return 0 }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        guard error == nil else { return 0 }
        return Int(result.int32Value)
    }

    static func empty() throws {
        guard let script = NSAppleScript(source: emptyScript) else {
            throw TrashDirectoryError.scriptUnavailable
        }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        if let error {
            let message = (error[NSAppleScript.errorMessage] as? String) ?? "Finder could not empty the Trash"
            throw TrashDirectoryError.finderError(message)
        }
    }

    static func paths() -> [URL] {
        guard let script = NSAppleScript(source: pathsScript) else { return [] }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        guard error == nil, let text = result.stringValue else { return [] }

        return text
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    private static let pathsScript = """
    tell application "Finder"
        set trashItems to every item of trash
        set out to ""
        repeat with t in trashItems
            set out to out & (POSIX path of (t as alias)) & linefeed
        end repeat
        return out
    end tell
    """

    private static let countScript = """
    tell application "Finder" to count of items in trash
    """

    private static let emptyScript = """
    tell application "Finder" to empty trash
    """

    private static func entry(for url: URL) -> FileEntry? {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        let exists = fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory)

        if exists {
            let values = try? url.resourceValues(forKeys: [
                .isDirectoryKey, .fileSizeKey, .contentModificationDateKey,
            ])
            return FileEntry(
                url: url,
                name: url.lastPathComponent,
                isDirectory: values?.isDirectory ?? isDirectory.boolValue,
                size: values?.isDirectory == true ? nil : Int64(values?.fileSize ?? 0),
                modified: values?.contentModificationDate ?? .distantPast
            )
        }

        return FileEntry(
            url: url,
            name: url.lastPathComponent,
            isDirectory: false,
            size: nil,
            modified: .distantPast
        )
    }
}