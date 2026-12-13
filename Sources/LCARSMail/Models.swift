import Foundation

enum TLSMode: String, Codable, CaseIterable, Identifiable {
    case implicit = "TLS"
    case startTLS = "STARTTLS"

    var id: String { rawValue }
}

enum MailProvider: String, Codable, CaseIterable, Identifiable {
    case demo = "DEMO"
    case gmail = "GMAIL"
    case icloud = "ICLOUD"
    case outlook = "OUTLOOK"
    case yahoo = "YAHOO"
    case fastmail = "FASTMAIL"
    case custom = "CUSTOM"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .demo: return "SUBSPACE DEMO"
        case .gmail: return "GMAIL"
        case .icloud: return "ICLOUD"
        case .outlook: return "OUTLOOK"
        case .yahoo: return "YAHOO"
        case .fastmail: return "FASTMAIL"
        case .custom: return "CUSTOM"
        }
    }

    var preset: MailEndpointPreset {
        switch self {
        case .demo:
            return MailEndpointPreset(
                imapHost: "", imapPort: 993, imapTLS: .implicit,
                smtpHost: "", smtpPort: 465, smtpTLS: .implicit
            )
        case .gmail:
            return MailEndpointPreset(
                imapHost: "imap.gmail.com", imapPort: 993, imapTLS: .implicit,
                smtpHost: "smtp.gmail.com", smtpPort: 465, smtpTLS: .implicit
            )
        case .icloud:
            return MailEndpointPreset(
                imapHost: "imap.mail.me.com", imapPort: 993, imapTLS: .implicit,
                smtpHost: "smtp.mail.me.com", smtpPort: 587, smtpTLS: .startTLS
            )
        case .outlook:
            return MailEndpointPreset(
                imapHost: "outlook.office365.com", imapPort: 993, imapTLS: .implicit,
                smtpHost: "smtp.office365.com", smtpPort: 587, smtpTLS: .startTLS
            )
        case .yahoo:
            return MailEndpointPreset(
                imapHost: "imap.mail.yahoo.com", imapPort: 993, imapTLS: .implicit,
                smtpHost: "smtp.mail.yahoo.com", smtpPort: 465, smtpTLS: .implicit
            )
        case .fastmail:
            return MailEndpointPreset(
                imapHost: "imap.fastmail.com", imapPort: 993, imapTLS: .implicit,
                smtpHost: "smtp.fastmail.com", smtpPort: 465, smtpTLS: .implicit
            )
        case .custom:
            return MailEndpointPreset(
                imapHost: "", imapPort: 993, imapTLS: .implicit,
                smtpHost: "", smtpPort: 587, smtpTLS: .startTLS
            )
        }
    }

    var helpNote: String {
        switch self {
        case .demo:
            return "Offline training buffer. No network required."
        case .gmail:
            return "Use an App Password. Google account 2-step verification must be on."
        case .icloud:
            return "Use an app-specific password from appleid.apple.com."
        case .outlook:
            return "Use the full address. Some tenants require an app password."
        case .yahoo:
            return "Generate an app password in Yahoo account security."
        case .fastmail:
            return "Use the Fastmail app password for IMAP."
        case .custom:
            return "Enter IMAP and SMTP hosts. Implicit TLS is 993/465; STARTTLS is usually 143/587."
        }
    }
}

struct MailEndpointPreset {
    var imapHost: String
    var imapPort: UInt16
    var imapTLS: TLSMode
    var smtpHost: String
    var smtpPort: UInt16
    var smtpTLS: TLSMode
}

struct MailAccount: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var displayName: String
    var email: String
    var username: String
    var provider: MailProvider
    var imapHost: String
    var imapPort: UInt16
    var imapTLS: TLSMode
    var smtpHost: String
    var smtpPort: UInt16
    var smtpTLS: TLSMode
    var isDemo: Bool

    var shortLabel: String {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name.uppercased() }
        return email.uppercased()
    }

    static func demo() -> MailAccount {
        MailAccount(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000047")!,
            displayName: "Subspace Demo",
            email: "ops@lcars.local",
            username: "ops",
            provider: .demo,
            imapHost: "",
            imapPort: 993,
            imapTLS: .implicit,
            smtpHost: "",
            smtpPort: 465,
            smtpTLS: .implicit,
            isDemo: true
        )
    }

    static func blank(provider: MailProvider = .gmail) -> MailAccount {
        let preset = provider.preset
        return MailAccount(
            id: UUID(),
            displayName: "",
            email: "",
            username: "",
            provider: provider,
            imapHost: preset.imapHost,
            imapPort: preset.imapPort,
            imapTLS: preset.imapTLS,
            smtpHost: preset.smtpHost,
            smtpPort: preset.smtpPort,
            smtpTLS: preset.smtpTLS,
            isDemo: false
        )
    }

    mutating func applyProvider(_ provider: MailProvider) {
        self.provider = provider
        let preset = provider.preset
        if provider != .custom {
            imapHost = preset.imapHost
            imapPort = preset.imapPort
            imapTLS = preset.imapTLS
            smtpHost = preset.smtpHost
            smtpPort = preset.smtpPort
            smtpTLS = preset.smtpTLS
        }
        isDemo = provider == .demo
    }
}

enum FolderRole: String, Codable, CaseIterable {
    case inbox, sent, drafts, trash, junk, archive, flagged, other

    var railTitle: String {
        switch self {
        case .inbox: return "INBOX"
        case .sent: return "SENT"
        case .drafts: return "DRAFTS"
        case .trash: return "TRASH"
        case .junk: return "SPAM"
        case .archive: return "ARCHIVE"
        case .flagged: return "FLAGGED"
        case .other: return "SECTOR"
        }
    }
}

struct MailFolder: Identifiable, Hashable, Codable {
    var path: String
    var delimiter: String
    var displayName: String
    var role: FolderRole
    var unseen: Int
    var exists: Int
    var selectable: Bool

    var id: String { path }

    var railLabel: String {
        if role != .other { return role.railTitle }
        return displayName.uppercased()
    }

    var filingLabel: String {
        let sep = delimiter.first ?? "/"
        let parts = path.split(separator: sep).map(String.init)
        if parts.count > 1 {
            return parts.map { $0.uppercased() }.joined(separator: " / ")
        }
        return displayName.uppercased()
    }
}

struct MailAddress: Hashable, Codable, Sendable {
    var name: String?
    var mailbox: String
    var host: String

    var email: String {
        if mailbox.isEmpty { return "" }
        if host.isEmpty { return mailbox }
        return "\(mailbox)@\(host)"
    }

    var display: String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty { return trimmed }
        return email
    }

    var formatted: String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty { return email }
        return "\(trimmed) <\(email)>"
    }

    static func parseList(_ raw: String) -> [MailAddress] {
        let pieces = splitAddresses(raw)
        return pieces.compactMap { parseOne($0) }
    }

    static func parseOne(_ raw: String) -> MailAddress? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let start = trimmed.lastIndex(of: "<"),
           let end = trimmed.lastIndex(of: ">"),
           start < end {
            let name = String(trimmed[..<start]).trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            let email = String(trimmed[trimmed.index(after: start)..<end])
            return fromEmail(email, name: name.isEmpty ? nil : name)
        }
        return fromEmail(trimmed, name: nil)
    }

    static func fromEmail(_ email: String, name: String?) -> MailAddress {
        let clean = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if let at = clean.firstIndex(of: "@") {
            return MailAddress(
                name: name,
                mailbox: String(clean[..<at]),
                host: String(clean[clean.index(after: at)...])
            )
        }
        return MailAddress(name: name, mailbox: clean, host: "")
    }

    private static func splitAddresses(_ raw: String) -> [String] {
        var result: [String] = []
        var current = ""
        var depth = 0
        var quoted = false
        for ch in raw {
            if ch == "\"" { quoted.toggle() }
            if !quoted {
                if ch == "<" { depth += 1 }
                if ch == ">" { depth -= 1 }
                if ch == "," && depth == 0 {
                    result.append(current)
                    current = ""
                    continue
                }
            }
            current.append(ch)
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty {
            result.append(current)
        }
        return result
    }
}

struct MailFlags: Hashable, Codable, Sendable {
    var seen: Bool = false
    var flagged: Bool = false
    var answered: Bool = false
    var draft: Bool = false
    var deleted: Bool = false

    static func parse(_ tokens: [String]) -> MailFlags {
        var flags = MailFlags()
        for token in tokens {
            switch token.uppercased() {
            case "\\SEEN": flags.seen = true
            case "\\FLAGGED": flags.flagged = true
            case "\\ANSWERED": flags.answered = true
            case "\\DRAFT": flags.draft = true
            case "\\DELETED": flags.deleted = true
            default: break
            }
        }
        return flags
    }
}

struct MailHeader: Identifiable, Hashable, Codable, Sendable {
    var accountID: UUID
    var folderPath: String
    var uid: UInt32
    var subject: String
    var from: [MailAddress]
    var to: [MailAddress]
    var cc: [MailAddress]
    var date: Date
    var flags: MailFlags
    var size: Int
    var snippet: String
    var hasAttachment: Bool
    var messageID: String?
    var inReplyTo: String?

    var id: String { "\(accountID.uuidString):\(folderPath):\(uid)" }

    var fromLine: String {
        from.first?.display.uppercased() ?? "UNKNOWN ORIGIN"
    }

    var subjectLine: String {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "(NO SUBJECT)" : trimmed
    }
}

struct MailAttachment: Identifiable, Hashable, Codable, Sendable {
    var id: UUID
    var filename: String
    var mimeType: String
    var size: Int
    var data: Data
    var section: String?
    var encoding: String?

    init(
        id: UUID = UUID(),
        filename: String,
        mimeType: String,
        data: Data,
        section: String? = nil,
        encoding: String? = nil
    ) {
        self.id = id
        self.filename = filename
        self.mimeType = mimeType
        self.size = data.count
        self.data = data
        self.section = section
        self.encoding = encoding
    }

    init(
        id: UUID = UUID(),
        filename: String,
        mimeType: String,
        size: Int,
        data: Data = Data(),
        section: String? = nil,
        encoding: String? = nil
    ) {
        self.id = id
        self.filename = filename
        self.mimeType = mimeType
        self.size = size
        self.data = data
        self.section = section
        self.encoding = encoding
    }
}

struct MailBodyParts: Sendable {
    var header: Data
    var text: String
    var html: String?
    var attachments: [MailAttachment]
}

struct MailBody: Codable, Sendable {
    var header: MailHeader
    var text: String
    var html: String?
    var attachments: [MailAttachment]
    var rawHeaders: String
}

enum LinkState: String {
    case demo = "DEMO"
    case offline = "OFFLINE"
    case acquiring = "ACQUIRING"
    case linked = "LINK"
    case alert = "ALERT"
}

enum ReaderMode: String, CaseIterable, Identifiable {
    case plain = "PLAIN"
    case visual = "VISUAL"
    var id: String { rawValue }
}

enum MailDialog: Equatable {
    case none
    case accountSetup(MailAccount)
    case confirmPurge
    case confirmPurgeAll
    case confirmEmptyTrash
    case confirmEmptySpam
    case confirmRemoveAccount
    case confirmDeleteContact
    case moveToFolder
    case error(String)
}

enum ComposeField {
    case to, cc, bcc
}

struct ComposeDraft: Equatable {
    var mode: Mode = .new
    var to: String = ""
    var cc: String = ""
    var bcc: String = ""
    var subject: String = ""
    var body: String = ""
    var inReplyTo: String?
    var references: String?

    enum Mode: String {
        case new = "TRANSMIT"
        case reply = "REPLY"
        case replyAll = "REPLY ALL"
        case forward = "RELAY"
    }

    var isEmpty: Bool {
        to.trimmingCharacters(in: .whitespaces).isEmpty
            && cc.trimmingCharacters(in: .whitespaces).isEmpty
            && subject.trimmingCharacters(in: .whitespaces).isEmpty
            && body.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

enum MailAction: String {
    case compose
    case reply
    case replyAll
    case forward
    case delete
    case toggleRead
    case toggleFlag
    case sync
    case focusSearch
    case nextMessage
    case prevMessage
    case toggleStardate
    case toggleUTC
    case accounts
    case inbox
    case markAllRead
    case deleteAll
    case emptyTrash
    case emptySpam
    case moveToSpam
    case moveToFolder
    case showMail
    case showRoster
    case newContact
    case importMacOS
    case importContacts
    case exportContact
    case addOrigin
    case deleteContact
}

extension Notification.Name {
    static let lcarsMailAction = Notification.Name("lcars.mail.action")
}
