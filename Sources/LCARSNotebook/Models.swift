import Foundation

enum EditorMode: String, CaseIterable, Identifiable {
    case compose = "COMPOSE"
    case view = "VIEW"

    var id: String { rawValue }
}

enum NoteSort: String, CaseIterable, Identifiable {
    case updated = "UPDATED"
    case created = "CREATED"
    case title = "TITLE"

    var id: String { rawValue }
}

enum LibraryFilter: Equatable, Hashable {
    case all
    case pinned
    case notebook(UUID)

    var notebookID: UUID? {
        if case .notebook(let id) = self { return id }
        return nil
    }
}

struct Notebook: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String
    var colorIndex: Int
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        colorIndex: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.colorIndex = colorIndex
        self.createdAt = createdAt
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "UNNAMED PAD" : trimmed.uppercased()
    }
}

struct Note: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var notebookID: UUID
    var title: String
    var body: String
    var tags: [String]
    var pinned: Bool
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        notebookID: UUID,
        title: String = "",
        body: String = "",
        tags: [String] = [],
        pinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.notebookID = notebookID
        self.title = title
        self.body = body
        self.tags = tags
        self.pinned = pinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let first = body.split(whereSeparator: \.isNewline).first {
            let line = first.trimmingCharacters(in: CharacterSet(charactersIn: "#*- ").union(.whitespaces))
            if !line.isEmpty { return String(line.prefix(72)) }
        }
        return "UNTITLED RECORD"
    }

    var preview: String {
        body
            .replacingOccurrences(of: "```[\\s\\S]*?```", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "!\\[[^\\]]*\\]\\([^\\)]*\\)", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "[#>*_`\\[\\]()]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var wordCount: Int {
        body.split { $0.isWhitespace || $0.isNewline }.count
    }

    var visualCount: Int {
        LCARSMedia.sources(in: body).filter { !LCARSAudio.isAudioSource($0) }.count
    }

    var audioCount: Int {
        LCARSAudio.sources(in: body).count
    }

    var ledger: LedgerSummary? {
        Ledger.summary(of: body)
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        let hay = (title + " " + body + " " + tags.joined(separator: " ")).localizedCaseInsensitiveContains(q)
        return hay
    }
}

struct LibraryDocument: Codable, Equatable {
    var notebooks: [Notebook]
    var notes: [Note]
    var schemaVersion: Int

    static let currentSchema = 1

    static var empty: LibraryDocument {
        LibraryDocument(notebooks: [], notes: [], schemaVersion: currentSchema)
    }
}

enum LCARSNotebookAction: String {
    case newNote
    case newNotebook
    case duplicate
    case deleteNote
    case togglePin
    case focusSearch
    case compose
    case view
    case export
    case exportHTML
    case exportVisibleHTML
    case importFile
    case importMessages
    case attachImage
    case recordAudio
    case attachAudio
    case revealLibrary
    case reclaimStorage
    case fontPlus
    case fontMinus
    case nextNote
    case prevNote
    case toggleStardateMode
    case toggleUTC
}

extension Notification.Name {
    static let lcarsNotebookAction = Notification.Name("lcars.notebook.action")
    static let lcarsNotebookInsertText = Notification.Name("lcars.notebook.insertText")
}
