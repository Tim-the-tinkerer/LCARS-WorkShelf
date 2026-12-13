import AppKit
import Contacts
import Foundation
import SQLite3
import UniformTypeIdentifiers

struct MessageChat: Identifiable, Equatable, Hashable {
    let id: Int64
    let title: String
    let handleLabel: String
    let lastDate: Date
    let count: Int
    let isGroup: Bool
}

struct MessageLine: Equatable {
    let date: Date
    let fromMe: Bool
    let sender: String
    let text: String
    let attachmentPaths: [URL]
}

enum MessagesArchiveError: Error {
    case unauthorized
    case unreadable
    case query
}

enum MessagesArchive {
    static var defaultDatabase: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Messages/chat.db")
    }

    static var defaultFolder: URL {
        defaultDatabase.deletingLastPathComponent()
    }

    static func canReadDefault() -> Bool {
        FileManager.default.isReadableFile(atPath: defaultDatabase.path)
    }

    static func loadChats(from database: URL? = nil) throws -> [MessageChat] {
        try withCopy(of: database ?? defaultDatabase) { db in
            try chats(in: db)
        }
    }

    static func loadTranscript(chatID: Int64, from database: URL? = nil) throws -> [MessageLine] {
        try withCopy(of: database ?? defaultDatabase) { db in
            try messages(in: db, chatID: chatID)
        }
    }

    static func renderMarkdown(chat: MessageChat, lines: [MessageLine]) -> String {
        var parts: [String] = []
        parts.append("# MESSAGES — \(chat.title.uppercased())")
        parts.append("")
        parts.append("**Channel.** \(chat.handleLabel)")
        if let first = lines.first?.date, let last = lines.last?.date {
            parts.append("**Range.** \(earthStamp(first))  —  \(earthStamp(last))")
        }
        parts.append("**Count.** \(lines.count)")
        parts.append("")
        parts.append("---")
        parts.append("")

        var lastDay = ""
        for line in lines {
            let day = earthDay(line.date)
            if day != lastDay {
                parts.append("## \(day)")
                parts.append("")
                lastDay = day
            }
            let who = line.fromMe ? "YOU" : line.sender.uppercased()
            parts.append("**\(earthTime(line.date))**  ·  \(who)")
            if !line.text.isEmpty {
                parts.append(line.text)
            }
            for url in line.attachmentPaths {
                parts.append("![ \(url.deletingPathExtension().lastPathComponent) ](\(url.path))")
            }
            if line.text.isEmpty && line.attachmentPaths.isEmpty {
                parts.append("_empty transmission_")
            }
            parts.append("")
        }
        return parts.joined(separator: "\n")
    }

    static func openPrivacySettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles",
        ]
        for raw in candidates {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) { return }
        }
    }

    // MARK: - Database

    private static func withCopy<T>(of url: URL, _ body: (OpaquePointer) throws -> T) throws -> T {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw MessagesArchiveError.unauthorized
        }
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LCARSNotebook-messages-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let dest = tempRoot.appendingPathComponent("chat.db")
        try FileManager.default.copyItem(at: url, to: dest)
        for suffix in ["-wal", "-shm"] {
            let side = URL(fileURLWithPath: url.path + suffix)
            if FileManager.default.isReadableFile(atPath: side.path) {
                try? FileManager.default.copyItem(at: side, to: URL(fileURLWithPath: dest.path + suffix))
            }
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(dest.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            throw MessagesArchiveError.unreadable
        }
        defer { sqlite3_close(db) }
        return try body(db)
    }

    private static func chats(in db: OpaquePointer) throws -> [MessageChat] {
        let sql = """
        SELECT
          c.ROWID,
          IFNULL(c.display_name, ''),
          IFNULL(c.chat_identifier, ''),
          IFNULL(c.style, 0),
          MAX(m.date) AS last_date,
          COUNT(m.ROWID) AS n
        FROM chat c
        JOIN chat_message_join j ON j.chat_id = c.ROWID
        JOIN message m ON m.ROWID = j.message_id
        WHERE IFNULL(m.is_from_me, 0) IN (0, 1)
          AND IFNULL(m.associated_message_type, 0) = 0
        GROUP BY c.ROWID
        HAVING n > 0
        ORDER BY last_date DESC
        """
        let rows = try query(db, sql)
        let names = ContactIndex.shared
        return rows.compactMap { row in
            guard let id = row["ROWID"] as? Int64 else { return nil }
            let display = (row["display_name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            let identifier = row["chat_identifier"] as? String ?? ""
            let style = (row["style"] as? Int64) ?? 0
            let last = appleDate(row["last_date"] as? Int64 ?? 0)
            let count = Int(row["n"] as? Int64 ?? 0)
            let resolved = names.name(for: identifier) ?? identifier
            let title = display.isEmpty ? resolved : display
            return MessageChat(
                id: id,
                title: title.isEmpty ? "UNKNOWN CHANNEL" : title,
                handleLabel: identifier.isEmpty ? title : identifier,
                lastDate: last,
                count: count,
                isGroup: style == 43
            )
        }
    }

    private static func messages(in db: OpaquePointer, chatID: Int64) throws -> [MessageLine] {
        let sql = """
        SELECT
          m.ROWID,
          m.text,
          m.attributedBody,
          m.is_from_me,
          m.date,
          m.cache_has_attachments,
          h.id AS handle
        FROM message m
        JOIN chat_message_join j ON j.message_id = m.ROWID
        LEFT JOIN handle h ON h.ROWID = m.handle_id
        WHERE j.chat_id = ?
          AND IFNULL(m.associated_message_type, 0) = 0
        ORDER BY m.date ASC, m.ROWID ASC
        """
        let rows = try query(db, sql, bind: [chatID])
        let names = ContactIndex.shared
        var lines: [MessageLine] = []
        for row in rows {
            let text = clean(row["text"] as? String)
                ?? attributedText(row["attributedBody"] as? Data)
                ?? ""
            let fromMe = (row["is_from_me"] as? Int64 ?? 0) != 0
            let handle = row["handle"] as? String ?? ""
            let sender = fromMe ? "YOU" : (names.name(for: handle) ?? handle)
            let date = appleDate(row["date"] as? Int64 ?? 0)
            var attachments: [URL] = []
            if (row["cache_has_attachments"] as? Int64 ?? 0) != 0,
               let messageID = row["ROWID"] as? Int64 {
                attachments = attachmentURLs(in: db, messageID: messageID)
            }
            if text.isEmpty && attachments.isEmpty { continue }
            lines.append(MessageLine(
                date: date,
                fromMe: fromMe,
                sender: sender.isEmpty ? "UNKNOWN" : sender,
                text: text,
                attachmentPaths: attachments
            ))
        }
        return lines
    }

    private static func attachmentURLs(in db: OpaquePointer, messageID: Int64) -> [URL] {
        let sql = """
        SELECT a.filename
        FROM attachment a
        JOIN message_attachment_join j ON j.attachment_id = a.ROWID
        WHERE j.message_id = ?
        """
        guard let rows = try? query(db, sql, bind: [messageID]) else { return [] }
        return rows.compactMap { row in
            guard var raw = row["filename"] as? String, !raw.isEmpty else { return nil }
            if raw.hasPrefix("file://"), let url = URL(string: raw) {
                return url
            }
            if raw.hasPrefix("~") {
                raw = (raw as NSString).expandingTildeInPath
            }
            let url = URL(fileURLWithPath: raw)
            return FileManager.default.isReadableFile(atPath: url.path) ? url : nil
        }
    }

    // MARK: - SQLite

    private static func query(
        _ db: OpaquePointer,
        _ sql: String,
        bind: [Int64] = []
    ) throws -> [[String: Any]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw MessagesArchiveError.query
        }
        defer { sqlite3_finalize(statement) }
        for (index, value) in bind.enumerated() {
            sqlite3_bind_int64(statement, Int32(index + 1), value)
        }
        var rows: [[String: Any]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            var row: [String: Any] = [:]
            let columns = sqlite3_column_count(statement)
            for i in 0..<columns {
                let name = String(cString: sqlite3_column_name(statement, i))
                switch sqlite3_column_type(statement, i) {
                case SQLITE_INTEGER:
                    row[name] = sqlite3_column_int64(statement, i)
                case SQLITE_TEXT:
                    if let c = sqlite3_column_text(statement, i) {
                        row[name] = String(cString: c)
                    }
                case SQLITE_BLOB:
                    if let bytes = sqlite3_column_blob(statement, i) {
                        let length = Int(sqlite3_column_bytes(statement, i))
                        row[name] = Data(bytes: bytes, count: length)
                    }
                default:
                    break
                }
            }
            rows.append(row)
        }
        return rows
    }

    // MARK: - Text / dates

    private static func appleDate(_ value: Int64) -> Date {
        if value > 1_000_000_000_000 {
            return Date(timeIntervalSinceReferenceDate: TimeInterval(value) / 1_000_000_000)
        }
        if value > 0 {
            return Date(timeIntervalSinceReferenceDate: TimeInterval(value))
        }
        return Date(timeIntervalSinceReferenceDate: 0)
    }

    private static func attributedText(_ data: Data?) -> String? {
        guard let data, !data.isEmpty else { return nil }
        if let extracted = nsStringPayload(in: data) {
            return clean(extracted)
        }
        return clean(longestUTF8(in: data))
    }

    private static func nsStringPayload(in data: Data) -> String? {
        guard let marker = data.range(of: Data("NSString".utf8)) else { return nil }
        var cursor = marker.upperBound
        cursor = data.index(cursor, offsetBy: 5, limitedBy: data.endIndex) ?? data.endIndex
        guard cursor < data.endIndex else { return nil }
        var length = Int(data[cursor])
        cursor = data.index(after: cursor)
        if length == 0x81, cursor < data.endIndex {
            length = Int(data[cursor])
            cursor = data.index(after: cursor)
        } else if length == 0x82, data.distance(from: cursor, to: data.endIndex) >= 2 {
            length = Int(data[cursor]) << 8 + Int(data[data.index(after: cursor)])
            cursor = data.index(cursor, offsetBy: 2)
        }
        guard length > 0, data.distance(from: cursor, to: data.endIndex) >= length else { return nil }
        let end = data.index(cursor, offsetBy: length)
        return String(data: data[cursor..<end], encoding: .utf8)
    }

    private static func longestUTF8(in data: Data) -> String? {
        var best: String?
        var start = data.startIndex
        while start < data.endIndex {
            if let decoded = String(data: data[start...], encoding: .utf8), decoded.count > (best?.count ?? 0) {
                let trimmed = decoded.trimmingCharacters(in: .controlCharacters.union(.whitespacesAndNewlines))
                if trimmed.count >= 2 { best = trimmed }
                break
            }
            start = data.index(after: start)
        }
        return best
    }

    private static func clean(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        if let objectReplacement = UnicodeScalar(0xFFFC) {
            text = text.replacingOccurrences(of: String(Character(objectReplacement)), with: "")
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func earthStamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private static func earthDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func earthTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

private final class ContactIndex {
    static let shared = ContactIndex()

    private var cache: [String: String] = [:]
    private var ready = false

    func name(for identifier: String) -> String? {
        prepare()
        let key = normalize(identifier)
        if let hit = cache[key] { return hit }
        if identifier.hasPrefix("+"), let last = cache.first(where: { key.hasSuffix($0.key) || $0.key.hasSuffix(key) }) {
            return last.value
        }
        return nil
    }

    private func prepare() {
        guard !ready else { return }
        ready = true
        let store = CNContactStore()
        let status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .notDetermined {
            store.requestAccess(for: .contacts) { [weak self] ok, _ in
                if ok { self?.ready = false }
            }
            return
        }
        guard status == .authorized else { return }
        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        try? store.enumerateContacts(with: request) { contact, _ in
            let name = [contact.givenName, contact.familyName]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            let label = name.isEmpty ? contact.organizationName : name
            guard !label.isEmpty else { return }
            for phone in contact.phoneNumbers {
                self.cache[self.normalize(phone.value.stringValue)] = label
            }
            for email in contact.emailAddresses {
                self.cache[self.normalize(email.value as String)] = label
            }
        }
    }

    private func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.contains("@") { return trimmed }
        return trimmed.filter(\.isNumber)
    }
}
