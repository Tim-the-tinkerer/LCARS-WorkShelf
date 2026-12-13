import Foundation

enum BatchRenameMode: String, CaseIterable, Identifiable {
    case findReplace = "FIND / REPLACE"
    case sequence = "NUMBERED SEQUENCE"

    var id: String { rawValue }
}

enum BatchRename {
    struct Request: Equatable {
        var mode: BatchRenameMode = .findReplace
        var findText = ""
        var replaceText = ""
        var prefix = ""
        var suffix = ""
        var startNumber = 1
        var padDigits = 2
    }

    struct PlannedRename: Equatable {
        let source: URL
        let destination: URL
    }

    static func plan(for entries: [FileEntry], request: Request) -> [PlannedRename] {
        let sorted = entries.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }

        var plans: [PlannedRename] = []
        for (index, entry) in sorted.enumerated() {
            guard let newName = newName(for: entry, index: index, request: request) else { continue }
            guard newName != entry.name, !newName.isEmpty, !newName.contains("/") else { continue }
            let destination = entry.url.deletingLastPathComponent().appendingPathComponent(newName)
            guard destination.standardizedFileURL != entry.url.standardizedFileURL else { continue }
            plans.append(PlannedRename(source: entry.url, destination: destination))
        }
        return plans
    }

    private static func newName(for entry: FileEntry, index: Int, request: Request) -> String? {
        switch request.mode {
        case .findReplace:
            guard !request.findText.isEmpty else { return nil }
            let replaced = entry.name.replacingOccurrences(of: request.findText, with: request.replaceText)
            return replaced == entry.name ? nil : replaced
        case .sequence:
            let ext = entry.url.pathExtension
            let number = request.startNumber + index
            let numberText: String
            if request.padDigits > 0 {
                numberText = String(format: "%0*\(request.padDigits)d", number)
            } else {
                numberText = String(number)
            }
            if ext.isEmpty {
                return "\(request.prefix)\(numberText)\(request.suffix)"
            }
            return "\(request.prefix)\(numberText)\(request.suffix).\(ext)"
        }
    }
}