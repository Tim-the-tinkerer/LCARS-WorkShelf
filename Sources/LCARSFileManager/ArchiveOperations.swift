import Foundation

enum ArchiveFormat: Equatable {
    case zip
    case sevenZip
}

enum ArchiveOperationsError: LocalizedError {
    case unsupportedFormat
    case toolUnavailable(String)
    case commandFailed(String)
    case invalidSelection

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "UNSUPPORTED ARCHIVE FORMAT"
        case .toolUnavailable(let tool):
            return "\(tool) NOT AVAILABLE"
        case .commandFailed(let message):
            return message
        case .invalidSelection:
            return "INVALID SELECTION FOR ARCHIVE OPERATION"
        }
    }
}

enum ArchiveOperations {
    private static let zipPath = "/usr/bin/zip"
    private static let unzipPath = "/usr/bin/unzip"

    private static let zipExtensions: Set<String> = [
        "zip", "jar", "cbz", "epub", "apk", "war", "whl", "xpi", "vsix", "nbm", "kmz",
    ]

    static func format(for url: URL) -> ArchiveFormat? {
        let ext = url.pathExtension.lowercased()
        if zipExtensions.contains(ext) { return .zip }
        if ext == "7z" { return .sevenZip }
        return nil
    }

    static func canExtract(_ url: URL) -> Bool {
        guard let format = format(for: url) else { return false }
        switch format {
        case .zip:
            return FileManager.default.isExecutableFile(atPath: unzipPath)
        case .sevenZip:
            return ArchiveLocator.isAvailable
        }
    }

    static func canCompressToZip(sources: [URL]) -> Bool {
        !sources.isEmpty && FileManager.default.isExecutableFile(atPath: zipPath)
    }

    static func canCompressTo7z(sources: [URL]) -> Bool {
        !sources.isEmpty && ArchiveLocator.isAvailable
    }

    static func extract(
        archive: URL,
        fileManager: FileManager = .default
    ) throws -> URL {
        guard let archiveFormat = format(for: archive) else {
            throw ArchiveOperationsError.unsupportedFormat
        }

        let standardized = archive.standardizedFileURL
        let parent = standardized.deletingLastPathComponent()
        let baseName = standardized.deletingPathExtension().lastPathComponent
        let destination = uniqueExtractionFolder(
            baseName: baseName.isEmpty ? "EXTRACTED" : baseName,
            in: parent,
            fileManager: fileManager
        )

        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)

        do {
            switch archiveFormat {
            case .zip:
                try validateZipEntryNames(archive: standardized)
                try runUnzip(archive: standardized, destination: destination)
            case .sevenZip:
                try validateSevenZipEntryNames(archive: standardized)
                try runSevenZipExtract(archive: standardized, destination: destination)
            }
            try ExtractionPathSafety.verifyExtractedTree(root: destination, fileManager: fileManager)
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }

        return destination
    }

    static func compressToZip(
        sources: [URL],
        in directory: URL,
        fileManager: FileManager = .default
    ) throws -> URL {
        guard canCompressToZip(sources: sources) else {
            throw ArchiveOperationsError.toolUnavailable("ZIP")
        }

        let workingDirectory = directory.standardizedFileURL
        let names = try relativeItemNames(sources: sources, in: workingDirectory, fileManager: fileManager)
        let archiveURL = uniqueArchiveURL(
            sources: sources,
            format: .zip,
            in: workingDirectory,
            fileManager: fileManager
        )

        try runZipCreate(archive: archiveURL, itemNames: names, workingDirectory: workingDirectory)
        return archiveURL
    }

    static func compressTo7z(
        sources: [URL],
        in directory: URL,
        fileManager: FileManager = .default
    ) throws -> URL {
        guard canCompressTo7z(sources: sources) else {
            throw ArchiveOperationsError.toolUnavailable("7Z")
        }

        let workingDirectory = directory.standardizedFileURL
        let names = try relativeItemNames(sources: sources, in: workingDirectory, fileManager: fileManager)
        let archiveURL = uniqueArchiveURL(
            sources: sources,
            format: .sevenZip,
            in: workingDirectory,
            fileManager: fileManager
        )

        try runSevenZipCreate(archive: archiveURL, itemNames: names, workingDirectory: workingDirectory)
        return archiveURL
    }

    private static func uniqueExtractionFolder(
        baseName: String,
        in directory: URL,
        fileManager: FileManager
    ) -> URL {
        let initial = directory.appendingPathComponent(baseName, isDirectory: true)
        guard fileManager.fileExists(atPath: initial.path) else { return initial }

        for index in 2...999 {
            let candidate = directory.appendingPathComponent("\(baseName) \(index)", isDirectory: true)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }

        return directory.appendingPathComponent(
            "\(baseName) \(UUID().uuidString.prefix(6))",
            isDirectory: true
        )
    }

    private static func uniqueArchiveURL(
        sources: [URL],
        format: ArchiveFormat,
        in directory: URL,
        fileManager: FileManager
    ) -> URL {
        let ext = format == .zip ? "zip" : "7z"
        let baseName: String
        if sources.count == 1 {
            let name = sources[0].deletingPathExtension().lastPathComponent
            baseName = name.isEmpty ? "Archive" : name
        } else {
            baseName = "Archive"
        }

        let proposed = directory.appendingPathComponent("\(baseName).\(ext)")
        return FileOperations.uniqueCopyDestination(for: proposed, in: directory, fileManager: fileManager)
    }

    private static func relativeItemNames(
        sources: [URL],
        in directory: URL,
        fileManager: FileManager
    ) throws -> [String] {
        let directoryPath = directory.standardizedFileURL.path
        return try sources.map { source in
            let standardized = source.standardizedFileURL
            let parentPath = standardized.deletingLastPathComponent().standardizedFileURL.path
            guard parentPath == directoryPath, fileManager.fileExists(atPath: standardized.path) else {
                throw ArchiveOperationsError.invalidSelection
            }
            let name = standardized.lastPathComponent
            guard !name.isEmpty, name != ".", name != ".." else {
                throw ArchiveOperationsError.invalidSelection
            }
            return name
        }
    }

    private static func validateZipEntryNames(archive: URL) throws {
        guard FileManager.default.isExecutableFile(atPath: unzipPath) else {
            throw ArchiveOperationsError.toolUnavailable("UNZIP")
        }
        // zipinfo -1 lists one entry name per line. Fail closed if listing is unavailable —
        // do not extract without validating entry names first.
        let result = try ProcessRunner.run(
            executable: unzipPath,
            arguments: ["-Z1", archive.path]
        )
        guard result.exitCode == 0 else {
            let message = (result.stderr + result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ArchiveOperationsError.commandFailed(
                message.isEmpty ? "ARCHIVE LISTING FAILED — EXTRACTION BLOCKED" : message.uppercased()
            )
        }
        let names = result.stdout
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for name in names {
            guard ExtractionPathSafety.isSafeArchiveEntryName(name) else {
                throw ArchiveOperationsError.commandFailed(
                    ExtractionPathSafety.Error.unsafeEntry(name).errorDescription ?? "UNSAFE ARCHIVE ENTRY"
                )
            }
        }
    }

    private static func validateSevenZipEntryNames(archive: URL) throws {
        guard let sevenZip = ArchiveLocator.sevenZipPath else {
            throw ArchiveOperationsError.toolUnavailable("7Z")
        }
        let result = try ProcessRunner.run(
            executable: sevenZip,
            arguments: ["l", "-slt", "-ba", archive.path]
        )
        guard result.exitCode == 0 else {
            let message = (result.stderr + result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ArchiveOperationsError.commandFailed(
                message.isEmpty ? "7Z LISTING FAILED — EXTRACTION BLOCKED" : message.uppercased()
            )
        }
        for line in result.stdout.split(whereSeparator: \.isNewline) {
            let text = String(line)
            guard text.hasPrefix("Path = ") else { continue }
            let name = String(text.dropFirst("Path = ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name != archive.lastPathComponent else { continue }
            guard ExtractionPathSafety.isSafeArchiveEntryName(name) else {
                throw ArchiveOperationsError.commandFailed(
                    ExtractionPathSafety.Error.unsafeEntry(name).errorDescription ?? "UNSAFE ARCHIVE ENTRY"
                )
            }
        }
    }

    private static func runUnzip(archive: URL, destination: URL) throws {
        guard FileManager.default.isExecutableFile(atPath: unzipPath) else {
            throw ArchiveOperationsError.toolUnavailable("UNZIP")
        }

        let result = try ProcessRunner.run(
            executable: unzipPath,
            arguments: ["-q", "-o", archive.path, "-d", destination.path]
        )
        guard result.exitCode == 0 else {
            let message = (result.stderr + result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ArchiveOperationsError.commandFailed(message.isEmpty ? "UNZIP FAILED" : message.uppercased())
        }
    }

    private static func runZipCreate(
        archive: URL,
        itemNames: [String],
        workingDirectory: URL
    ) throws {
        let result = try ProcessRunner.run(
            executable: zipPath,
            arguments: ["-r", "-q", archive.path] + itemNames,
            workingDirectory: workingDirectory
        )
        guard result.exitCode == 0 else {
            let message = (result.stderr + result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ArchiveOperationsError.commandFailed(message.isEmpty ? "ZIP FAILED" : message.uppercased())
        }
    }

    private static func runSevenZipExtract(archive: URL, destination: URL) throws {
        guard let sevenZip = ArchiveLocator.sevenZipPath else {
            throw ArchiveOperationsError.toolUnavailable("7Z")
        }

        let outputDirectory = destination.path.hasSuffix("/") ? destination.path : destination.path + "/"
        let result = try ProcessRunner.run(
            executable: sevenZip,
            arguments: ["x", "-y", archive.path, "-o\(outputDirectory)"]
        )
        guard result.exitCode == 0 else {
            let message = (result.stderr + result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ArchiveOperationsError.commandFailed(message.isEmpty ? "7Z EXTRACT FAILED" : message.uppercased())
        }
    }

    private static func runSevenZipCreate(
        archive: URL,
        itemNames: [String],
        workingDirectory: URL
    ) throws {
        guard let sevenZip = ArchiveLocator.sevenZipPath else {
            throw ArchiveOperationsError.toolUnavailable("7Z")
        }

        let result = try ProcessRunner.run(
            executable: sevenZip,
            arguments: ["a", "-t7z", "-y", archive.path] + itemNames,
            workingDirectory: workingDirectory
        )
        guard result.exitCode == 0 else {
            let message = (result.stderr + result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ArchiveOperationsError.commandFailed(message.isEmpty ? "7Z COMPRESS FAILED" : message.uppercased())
        }
    }


}