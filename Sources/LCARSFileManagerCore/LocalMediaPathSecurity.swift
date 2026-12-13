import Foundation

/// Pure path rules for the loopback media server (token gate + root containment).
public enum LocalMediaPathSecurity {
    public enum RequestPathError: Error, Equatable {
        case missingToken
        case invalidToken
        case emptyRelativePath
        case unsafeRelativePath
        case escapedRoot
        case notFound
        case isDirectory
    }

    public struct ResolvedFile: Equatable {
        public let url: URL
        public let relativePath: String

        public init(url: URL, relativePath: String) {
            self.url = url
            self.relativePath = relativePath
        }
    }

    /// Parse `/token/relative/path` from a decoded URL path (leading slash optional).
    public static func parseTokenAndRelativePath(
        from decodedPath: String,
        expectedToken: String
    ) -> Result<(token: String, relative: String), RequestPathError> {
        let trimmed = decodedPath.hasPrefix("/") ? String(decodedPath.dropFirst()) : decodedPath
        guard !trimmed.isEmpty else { return .failure(.missingToken) }

        let parts = trimmed.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true)
        guard let first = parts.first else { return .failure(.missingToken) }
        let token = String(first)
        guard token == expectedToken else { return .failure(.invalidToken) }

        let relative = parts.count > 1 ? String(parts[1]) : ""
        guard !relative.isEmpty else { return .failure(.emptyRelativePath) }
        return .success((token, relative))
    }

    /// Join relative segments under root and verify symlink-resolved containment.
    public static func resolveFileURL(
        rootDirectory: URL,
        relativePath: String,
        fileManager: FileManager = .default
    ) -> Result<ResolvedFile, RequestPathError> {
        let components = relativePath.split(separator: "/").map(String.init)
        guard !components.isEmpty else { return .failure(.emptyRelativePath) }
        for component in components {
            guard ExtractionPathSafety.isSafeArchiveEntryName(component) else {
                return .failure(.unsafeRelativePath)
            }
        }

        var fileURL = rootDirectory
        for component in components {
            fileURL = fileURL.appendingPathComponent(component)
        }

        let resolvedRoot = rootDirectory.resolvingSymlinksInPath().standardizedFileURL
        let resolvedFile = fileURL.resolvingSymlinksInPath().standardizedFileURL
        guard ExtractionPathSafety.isContained(resolvedFile, in: resolvedRoot) else {
            return .failure(.escapedRoot)
        }

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: resolvedFile.path, isDirectory: &isDirectory) else {
            return .failure(.notFound)
        }
        if isDirectory.boolValue {
            return .failure(.isDirectory)
        }

        return .success(ResolvedFile(url: resolvedFile, relativePath: relativePath))
    }

    /// Accepts only opaque `null` or HTTP(S) origins whose host is exactly loopback.
    public static func isLoopbackOrigin(_ origin: String) -> Bool {
        let trimmed = origin.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "null" { return true }

        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased() else {
            return false
        }

        // Require exact host — not prefix matches like "localhost.example.com".
        return host == "localhost"
            || host == "127.0.0.1"
            || host == "::1"
            || host == "[::1]"
    }
}
