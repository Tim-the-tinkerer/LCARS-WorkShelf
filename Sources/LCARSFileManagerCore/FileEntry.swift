import Foundation
import UniformTypeIdentifiers

public struct FileEntry: Identifiable, Hashable, Sendable {
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let size: Int64?
    public let modified: Date

    public init(url: URL, name: String, isDirectory: Bool, size: Int64?, modified: Date) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
    }

    public var id: URL { url }

    public static func == (lhs: FileEntry, rhs: FileEntry) -> Bool {
        lhs.url == rhs.url
            && lhs.name == rhs.name
            && lhs.isDirectory == rhs.isDirectory
            && lhs.size == rhs.size
            && lhs.modified == rhs.modified
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(url)
        hasher.combine(name)
        hasher.combine(isDirectory)
        hasher.combine(size)
        hasher.combine(modified)
    }

    public var isApplicationBundle: Bool {
        if url.pathExtension.lowercased() == "app" { return true }
        if let values = try? url.resourceValues(forKeys: [.contentTypeKey]),
           let type = values.contentType,
           type.conforms(to: .application) {
            return true
        }
        return false
    }

    public var sizeLabel: String {
        guard let size, !isDirectory else { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    public var modifiedLabel: String {
        modified.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            .replacingOccurrences(of: "/", with: ".")
            .uppercased()
    }

    public var isHidden: Bool {
        name.hasPrefix(".")
    }

    public var icon: String {
        if isApplicationBundle { return "◎" }
        if isDirectory { return "◆" }
        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "gif", "webp", "heic": return "◇"
        case "mp3", "wav", "flac", "m4a", "aac": return "♪"
        case "mp4", "m4v", "mov", "avi", "mkv", "webm", "wmv", "flv", "mpg", "mpeg", "3gp", "ogv", "mts": return "▶"
        case "pdf", "doc", "docx": return "▤"
        case "zip", "tar", "gz", "7z": return "▧"
        case "dmg", "iso", "img", "cdr", "sparseimage", "sparsebundle": return "▣"
        case "py", "js", "ts", "html", "css", "json", "md", "txt", "swift": return "⌬"
        default: return "·"
        }
    }
}