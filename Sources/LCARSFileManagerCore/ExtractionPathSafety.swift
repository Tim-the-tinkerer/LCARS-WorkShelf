import Foundation

/// Validates archive entry names and post-extraction trees so extracts cannot escape
/// the chosen destination directory via `../`, absolute paths, or outbound symlinks.
public enum ExtractionPathSafety {
    public enum Error: LocalizedError, Equatable {
        case unsafeEntry(String)
        case escapedPath(String)
        case outboundSymlink(String)
        case enumerationFailed(String)

        public var errorDescription: String? {
            switch self {
            case .unsafeEntry(let name):
                return "UNSAFE ARCHIVE ENTRY: \(name)"
            case .escapedPath(let path):
                return "EXTRACTED PATH ESCAPED DESTINATION: \(path)"
            case .outboundSymlink(let path):
                return "EXTRACTED SYMLINK ESCAPED DESTINATION: \(path)"
            case .enumerationFailed(let detail):
                return "EXTRACT VERIFICATION FAILED: \(detail)"
            }
        }
    }

    /// Returns true for ordinary relative ZIP/7z entry names, including directory
    /// entries that end with a single trailing slash (`folder/`).
    ///
    /// Rejects absolute paths, `..` segments, empty mid-path segments (`//`), and
    /// Windows drive-style names.
    public static func isSafeArchiveEntryName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        // Absolute POSIX or Windows paths
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("\\") { return false }
        if trimmed.count >= 2, trimmed[trimmed.index(trimmed.startIndex, offsetBy: 1)] == ":" {
            return false
        }

        var normalized = trimmed.replacingOccurrences(of: "\\", with: "/")

        // Directory entries commonly end with a single trailing slash (e.g. "folder/").
        // Reject multiple trailing slashes ("folder//") while allowing exactly one.
        if normalized.hasSuffix("/") {
            if normalized.hasSuffix("//") { return false }
            normalized = String(normalized.dropLast())
            guard !normalized.isEmpty else { return false }
        }

        let parts = normalized.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        for part in parts {
            if part == ".." { return false }
            // Empty segment means mid-path "//" (or leading after strip of absolute).
            if part.isEmpty { return false }
        }
        return true
    }

    /// Walks `root` and ensures every file, directory, and symlink target stays inside it.
    /// Inspects package contents (`.app`, `.bundle`, …) and fails closed on enumeration errors.
    public static func verifyExtractedTree(
        root: URL,
        fileManager: FileManager = .default
    ) throws {
        let rootResolved = root.resolvingSymlinksInPath().standardizedFileURL
        let rootPath = rootResolved.path
        guard !rootPath.isEmpty else {
            throw Error.escapedPath(root.path)
        }

        var enumerationError: Swift.Error?
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey],
            options: [], // Do not skip package descendants — verify everything.
            errorHandler: { _, error in
                enumerationError = error
                return false // stop enumeration; fail closed
            }
        ) else {
            throw Error.enumerationFailed("UNABLE TO OPEN EXTRACT TREE")
        }

        while let item = enumerator.nextObject() as? URL {
            if let enumerationError {
                throw Error.enumerationFailed(enumerationError.localizedDescription.uppercased())
            }

            let values: URLResourceValues
            do {
                values = try item.resourceValues(forKeys: [.isSymbolicLinkKey])
            } catch {
                throw Error.enumerationFailed(error.localizedDescription.uppercased())
            }

            if values.isSymbolicLink == true {
                let destination = item.resolvingSymlinksInPath().standardizedFileURL
                if !isContained(destination, in: rootResolved) {
                    throw Error.outboundSymlink(item.path)
                }
                continue
            }

            let standardized = item.standardizedFileURL
            // Non-symlink entries must not escape even before full symlink resolution of parents.
            if !isContained(standardized, in: root.standardizedFileURL)
                && !isContained(standardized.resolvingSymlinksInPath().standardizedFileURL, in: rootResolved) {
                throw Error.escapedPath(item.path)
            }

            let resolved = item.resolvingSymlinksInPath().standardizedFileURL
            if !isContained(resolved, in: rootResolved) {
                throw Error.escapedPath(item.path)
            }
        }

        if let enumerationError {
            throw Error.enumerationFailed(enumerationError.localizedDescription.uppercased())
        }
    }

    public static func isContained(_ url: URL, in root: URL) -> Bool {
        let child = url.standardizedFileURL.path
        let parent = root.standardizedFileURL.path
        guard !child.isEmpty, !parent.isEmpty else { return false }
        if child == parent { return true }
        let prefix = parent.hasSuffix("/") ? parent : parent + "/"
        return child.hasPrefix(prefix)
    }
}
