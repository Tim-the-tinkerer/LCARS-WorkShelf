import Foundation

enum MailCache {
    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let url = base.appendingPathComponent("LCARSMail", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var accountsURL: URL {
        root.appendingPathComponent("accounts.json")
    }

    static func loadAccounts() -> [MailAccount] {
        guard let data = try? Data(contentsOf: accountsURL),
              let accounts = try? JSONDecoder().decode([MailAccount].self, from: data) else {
            return []
        }
        return accounts
    }

    static func saveAccounts(_ accounts: [MailAccount]) {
        if let data = try? JSONEncoder().encode(accounts) {
            try? data.write(to: accountsURL, options: .atomic)
        }
    }

    static func folderURL(accountID: UUID, path: String) -> URL {
        let safe = path
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        let url = root
            .appendingPathComponent(accountID.uuidString, isDirectory: true)
            .appendingPathComponent(safe, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func saveHeaders(_ headers: [MailHeader], accountID: UUID, path: String, uidValidity: Int) {
        let payload = CachedFolder(uidValidity: uidValidity, headers: headers)
        let url = folderURL(accountID: accountID, path: path).appendingPathComponent("index.json")
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func loadHeaders(accountID: UUID, path: String) -> (uidValidity: Int, headers: [MailHeader])? {
        let url = folderURL(accountID: accountID, path: path).appendingPathComponent("index.json")
        guard let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(CachedFolder.self, from: data) else {
            return nil
        }
        return (payload.uidValidity, payload.headers)
    }

    static func saveRFC822(_ data: Data, accountID: UUID, path: String, uid: UInt32) {
        let url = folderURL(accountID: accountID, path: path).appendingPathComponent("uid-\(uid).eml")
        try? data.write(to: url, options: .atomic)
    }

    static func loadRFC822(accountID: UUID, path: String, uid: UInt32) -> Data? {
        let url = folderURL(accountID: accountID, path: path).appendingPathComponent("uid-\(uid).eml")
        return try? Data(contentsOf: url)
    }

    static func saveDisplayBody(_ body: CachedDisplayBody, accountID: UUID, path: String, uid: UInt32) {
        var stored = body
        stored.attachments = stored.attachments.map { item in
            var next = item
            next.data = Data()
            return next
        }
        let url = displayURL(accountID: accountID, path: path, uid: uid)
        if let data = try? JSONEncoder().encode(stored) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func loadDisplayBody(accountID: UUID, path: String, uid: UInt32) -> CachedDisplayBody? {
        let url = displayURL(accountID: accountID, path: path, uid: uid)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CachedDisplayBody.self, from: data)
    }

    private static func displayURL(accountID: UUID, path: String, uid: UInt32) -> URL {
        folderURL(accountID: accountID, path: path).appendingPathComponent("uid-\(uid).display.json")
    }

    static func removeAccount(_ id: UUID) {
        let url = root.appendingPathComponent(id.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: url)
    }

    static func clearFolder(accountID: UUID, path: String) {
        let url = folderURL(accountID: accountID, path: path)
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    private struct CachedFolder: Codable {
        var uidValidity: Int
        var headers: [MailHeader]
    }
}

struct CachedDisplayBody: Codable, Sendable {
    var text: String
    var html: String?
    var rawHeaders: String
    var attachments: [MailAttachment]
}
