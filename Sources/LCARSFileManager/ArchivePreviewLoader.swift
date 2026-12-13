import Foundation
import UniformTypeIdentifiers

struct ArchiveEntry: Identifiable, Equatable {
    let path: String
    let isDirectory: Bool
    let uncompressedSize: Int64
    let compressedSize: Int64?

    var id: String { path }

    var displayName: String {
        if path.hasSuffix("/") {
            return String(path.dropLast())
        }
        return (path as NSString).lastPathComponent
    }

    var parentPath: String {
        let normalized = path.hasSuffix("/") ? String(path.dropLast()) : path
        return (normalized as NSString).deletingLastPathComponent
    }
}

struct ArchivePreviewResult: Equatable {
    let format: String
    let entries: [ArchiveEntry]
    let archiveSize: Int64
    let totalUncompressedSize: Int64
    let truncated: Bool
    let loaderNote: String?

    var fileCount: Int { entries.filter { !$0.isDirectory }.count }
    var directoryCount: Int { entries.filter(\.isDirectory).count }

    var summaryNote: String {
        var parts = [
            "\(format) — \(fileCount) FILE(S), \(directoryCount) FOLDER(S)",
            ByteCountFormatter.string(fromByteCount: totalUncompressedSize, countStyle: .file) + " UNCOMPRESSED",
        ]
        if truncated {
            parts.append("LISTING TRUNCATED")
        }
        if let loaderNote, !loaderNote.isEmpty {
            parts.append(loaderNote)
        }
        return parts.joined(separator: " — ")
    }
}

enum ArchivePreviewLoader {
    static let maxEntries = 5_000

    private static let zipExtensions: Set<String> = [
        "zip", "jar", "cbz", "epub", "apk", "war", "whl", "xpi", "vsix", "nbm", "kmz",
    ]

    private static let sevenZipExtensions: Set<String> = ["7z"]

    static func isArchiveFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if zipExtensions.contains(ext) || sevenZipExtensions.contains(ext) { return true }
        if let type = UTType(filenameExtension: ext), type.conforms(to: .zip) {
            return true
        }
        return false
    }

    static func canPreview(_ url: URL) -> Bool {
        guard isArchiveFile(url) else { return false }
        if isZipArchive(url) { return true }
        if isSevenZipArchive(url) { return ArchiveLocator.isAvailable }
        return false
    }

    static func load(from url: URL) async -> ArchivePreviewResult {
        if let cached = FilePresentationCache.cachedArchivePreview(for: url) {
            return cached
        }

        let result = await Task.detached(priority: .userInitiated) {
            if shouldCoordinateAccess(for: url) {
                return loadWithCoordination(url: url)
            }
            return loadCoordinated(from: url, originalURL: url)
        }.value

        if !result.entries.isEmpty {
            FilePresentationCache.storeArchivePreview(result, for: url)
        }
        return result
    }

    private static func shouldCoordinateAccess(for url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey]) else {
            return false
        }
        // NSFileCoordinator can block indefinitely on some network mounts (SMB).
        // Reserve it for iCloud/ubiquitous items only.
        return values.isUbiquitousItem == true
    }

    private static func loadWithCoordination(url: URL) -> ArchivePreviewResult {
        var coordinationError: NSError?
        var coordinatedResult: ArchivePreviewResult?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(
            readingItemAt: url,
            options: .withoutChanges,
            error: &coordinationError
        ) { readURL in
            coordinatedResult = loadCoordinated(from: readURL, originalURL: url)
        }

        if let coordinationError {
            return failureResult(
                for: url,
                message: coordinationError.localizedDescription.uppercased()
            )
        }
        return coordinatedResult ?? failureResult(for: url, message: "ARCHIVE ACCESS FAILED")
    }

    private static func loadCoordinated(from url: URL, originalURL: URL) -> ArchivePreviewResult {
        do {
            if isZipArchive(originalURL) {
                return try loadZip(from: url, displayURL: originalURL)
            }
            if isSevenZipArchive(originalURL) {
                return try loadSevenZip(from: url, displayURL: originalURL)
            }
            throw ArchivePreviewError.unsupportedFormat
        } catch {
            return failureResult(for: originalURL, message: error.localizedDescription)
        }
    }

    private static func failureResult(for url: URL, message: String) -> ArchivePreviewResult {
        ArchivePreviewResult(
            format: formatLabel(for: url),
            entries: [],
            archiveSize: archiveFileSize(url),
            totalUncompressedSize: 0,
            truncated: false,
            loaderNote: message.uppercased()
        )
    }

    private static func isZipArchive(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if zipExtensions.contains(ext) { return true }
        if let type = UTType(filenameExtension: ext), type.conforms(to: .zip) {
            return true
        }
        return false
    }

    private static func isSevenZipArchive(_ url: URL) -> Bool {
        sevenZipExtensions.contains(url.pathExtension.lowercased())
    }

    private static func formatLabel(for url: URL) -> String {
        isSevenZipArchive(url) ? "7Z" : "ZIP"
    }

    private static func archiveFileSize(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    private static func loadZip(from url: URL, displayURL: URL) throws -> ArchivePreviewResult {
        if NetworkVolume.isNetworkURL(displayURL) {
            return try loadZipViaExternalTools(from: url, displayURL: displayURL)
        }

        do {
            return try makeZipResult(
                entries: ZipArchiveLister.entries(at: url, maxEntries: maxEntries),
                displayURL: displayURL
            )
        } catch {
            return try loadZipViaExternalTools(from: url, displayURL: displayURL)
        }
    }

    private static func makeZipResult(entries: [ArchiveEntry], displayURL: URL) -> ArchivePreviewResult {
        let sorted = sortEntries(entries)
        let truncated = entries.count >= maxEntries
        let total = sorted.reduce(Int64(0)) { partial, entry in
            entry.isDirectory ? partial : partial + max(0, entry.uncompressedSize)
        }
        return ArchivePreviewResult(
            format: "ZIP",
            entries: sorted,
            archiveSize: archiveFileSize(displayURL),
            totalUncompressedSize: total,
            truncated: truncated,
            loaderNote: nil
        )
    }

    private static func loadZipViaExternalTools(from url: URL, displayURL: URL) throws -> ArchivePreviewResult {
        if ArchiveLocator.isAvailable {
            do {
                return makeZipResult(
                    entries: try runSevenZipListing(at: url, maxEntries: maxEntries),
                    displayURL: displayURL
                )
            } catch {
                // Fall through to unzip.
            }
        }

        return makeZipResult(
            entries: try runUnzipListing(at: url, maxEntries: maxEntries),
            displayURL: displayURL
        )
    }

    private static func loadSevenZip(from url: URL, displayURL: URL) throws -> ArchivePreviewResult {
        let entries = try runSevenZipListing(at: url, maxEntries: maxEntries)
        let sorted = sortEntries(entries)
        let truncated = entries.count >= maxEntries
        let total = sorted.reduce(Int64(0)) { partial, entry in
            entry.isDirectory ? partial : partial + max(0, entry.uncompressedSize)
        }

        return ArchivePreviewResult(
            format: "7Z",
            entries: sorted,
            archiveSize: archiveFileSize(displayURL),
            totalUncompressedSize: total,
            truncated: truncated,
            loaderNote: nil
        )
    }

    private static func runSevenZipListing(at url: URL, maxEntries: Int) throws -> [ArchiveEntry] {
        guard let sevenZip = ArchiveLocator.sevenZipPath else {
            throw ArchivePreviewError.sevenZipUnavailable
        }

        let result = try ProcessRunner.run(
            executable: sevenZip,
            arguments: ["l", "-slt", "-ba", "-bd", "-bb0", url.path]
        )

        guard result.exitCode == 0 else {
            let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ArchivePreviewError.commandFailed(message.isEmpty ? "7Z LISTING FAILED" : message)
        }

        var entries = parseSevenZipListing(result.stdout)
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }
        return entries
    }

    private static func runUnzipListing(at url: URL, maxEntries: Int) throws -> [ArchiveEntry] {
        let unzipPath = "/usr/bin/unzip"
        guard FileManager.default.isExecutableFile(atPath: unzipPath) else {
            throw ArchivePreviewError.commandFailed("UNZIP NOT AVAILABLE")
        }

        let result = try ProcessRunner.run(executable: unzipPath, arguments: ["-l", url.path])

        guard result.exitCode == 0 else {
            let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ArchivePreviewError.commandFailed(message.isEmpty ? "UNZIP LISTING FAILED" : message)
        }

        return parseUnzipListing(result.stdout, maxEntries: maxEntries)
    }



    private static func parseUnzipListing(_ text: String, maxEntries: Int) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        var inListing = false

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if line.contains("----") {
                inListing.toggle()
                continue
            }
            guard inListing else { continue }

            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            let parts = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
            guard parts.count >= 4, let size = Int64(parts[0]) else { continue }

            let name = parts.dropFirst(3).joined(separator: " ")
            guard !name.isEmpty, !name.hasPrefix("---") else { continue }

            let isDirectory = name.hasSuffix("/")
            entries.append(
                ArchiveEntry(
                    path: name,
                    isDirectory: isDirectory,
                    uncompressedSize: isDirectory ? 0 : size,
                    compressedSize: nil
                )
            )

            if entries.count >= maxEntries {
                break
            }
        }

        return entries
    }

    private static func parseSevenZipListing(_ text: String) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        var currentPath: String?
        var currentSize: Int64 = 0
        var currentPackedSize: Int64?
        var currentIsDirectory = false
        var sawAttributes = false

        func resetCurrent() {
            currentPath = nil
            currentSize = 0
            currentPackedSize = nil
            currentIsDirectory = false
            sawAttributes = false
        }

        func flush() {
            guard let path = currentPath, !path.isEmpty, sawAttributes else {
                resetCurrent()
                return
            }
            entries.append(
                ArchiveEntry(
                    path: currentIsDirectory && !path.hasSuffix("/") ? path + "/" : path,
                    isDirectory: currentIsDirectory,
                    uncompressedSize: currentSize,
                    compressedSize: currentPackedSize
                )
            )
            resetCurrent()
        }

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line == "--" { continue }
            if line.hasPrefix("Path = ") {
                flush()
                currentPath = String(line.dropFirst("Path = ".count))
                continue
            }
            if line.hasPrefix("Size = ") {
                currentSize = Int64(line.dropFirst("Size = ".count)) ?? 0
                continue
            }
            if line.hasPrefix("Packed Size = ") {
                currentPackedSize = Int64(line.dropFirst("Packed Size = ".count))
                continue
            }
            if line.hasPrefix("Attributes = ") {
                let attributes = String(line.dropFirst("Attributes = ".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                currentIsDirectory = attributes == "D"
                    || attributes.hasPrefix("D_")
                    || attributes.hasPrefix("D ")
                    || attributes.contains(" D")
                sawAttributes = true
            }
        }

        flush()
        return entries
    }

    private static func sortEntries(_ entries: [ArchiveEntry]) -> [ArchiveEntry] {
        entries.sorted {
            if $0.isDirectory != $1.isDirectory {
                return $0.isDirectory && !$1.isDirectory
            }
            return $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending
        }
    }
}

enum ArchivePreviewError: LocalizedError {
    case unsupportedFormat
    case sevenZipUnavailable
    case commandFailed(String)
    case invalidZip

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "UNSUPPORTED ARCHIVE FORMAT"
        case .sevenZipUnavailable:
            return "7Z TOOL NOT FOUND — BREW INSTALL SEVENZIP"
        case .commandFailed(let message):
            return message.uppercased()
        case .invalidZip:
            return "INVALID OR CORRUPT ZIP ARCHIVE"
        }
    }
}

private enum ZipArchiveLister {
    private static let localHeaderSignature: UInt32 = 0x04034b50
    private static let centralDirectorySignature: UInt32 = 0x02014b50
    private static let endOfCentralDirectorySignature: UInt32 = 0x06054b50

    static func entries(at url: URL, maxEntries: Int) throws -> [ArchiveEntry] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let fileSize = try handle.seekToEnd()
        guard fileSize >= 22 else { throw ArchivePreviewError.invalidZip }

        let eocdOffset = try locateEndOfCentralDirectory(in: handle, fileSize: fileSize)
        try handle.seek(toOffset: eocdOffset)
        let eocd = try readExactly(from: handle, count: 22)
        guard readUInt32(eocd, at: 0) == endOfCentralDirectorySignature else {
            throw ArchivePreviewError.invalidZip
        }

        let entryCount = Int(readUInt16(eocd, at: 10))
        let centralDirectorySize = Int(readUInt32(eocd, at: 12))
        let centralDirectoryOffset = Int(readUInt32(eocd, at: 16))

        guard entryCount >= 0, centralDirectorySize >= 0, centralDirectoryOffset >= 0 else {
            throw ArchivePreviewError.invalidZip
        }

        try handle.seek(toOffset: UInt64(centralDirectoryOffset))
        let centralDirectory = try readExactly(from: handle, count: centralDirectorySize)

        var entries: [ArchiveEntry] = []
        var offset = 0
        let limit = min(entryCount, maxEntries)

        while offset + 46 <= centralDirectory.count, entries.count < limit {
            guard readUInt32(centralDirectory, at: offset) == centralDirectorySignature else { break }

            var uncompressedSize = Int64(readUInt32(centralDirectory, at: offset + 24))
            var compressedSize = Int64(readUInt32(centralDirectory, at: offset + 20))
            let fileNameLength = Int(readUInt16(centralDirectory, at: offset + 28))
            let extraFieldLength = Int(readUInt16(centralDirectory, at: offset + 30))
            let commentLength = Int(readUInt16(centralDirectory, at: offset + 32))
            let externalAttributes = readUInt32(centralDirectory, at: offset + 38)

            let nameStart = offset + 46
            let nameEnd = nameStart + fileNameLength
            guard nameEnd <= centralDirectory.count else { break }

            let nameData = centralDirectory[nameStart..<nameEnd]
            guard let name = String(data: nameData, encoding: .utf8), !name.isEmpty else {
                offset = nameEnd + extraFieldLength + commentLength
                continue
            }

            if uncompressedSize == 0xFFFF_FFFF || compressedSize == 0xFFFF_FFFF {
                let extraStart = nameEnd
                let extraEnd = extraStart + extraFieldLength
                if extraEnd <= centralDirectory.count {
                    let extra = centralDirectory[extraStart..<extraEnd]
                    if let zip64 = parseZip64Extra(extra) {
                        if uncompressedSize == 0xFFFF_FFFF, let size = zip64.uncompressed {
                            uncompressedSize = size
                        }
                        if compressedSize == 0xFFFF_FFFF, let size = zip64.compressed {
                            compressedSize = size
                        }
                    }
                }
            }

            let isDirectory = name.hasSuffix("/") || (externalAttributes & 0x10) != 0

            entries.append(
                ArchiveEntry(
                    path: isDirectory && !name.hasSuffix("/") ? name + "/" : name,
                    isDirectory: isDirectory,
                    uncompressedSize: isDirectory ? 0 : uncompressedSize,
                    compressedSize: isDirectory ? nil : compressedSize
                )
            )

            offset = nameEnd + extraFieldLength + commentLength
        }

        return entries
    }

    private static func locateEndOfCentralDirectory(in handle: FileHandle, fileSize: UInt64) throws -> UInt64 {
        let maxComment = 65_535
        let searchLength = min(fileSize, UInt64(22 + maxComment))
        let start = fileSize - searchLength
        try handle.seek(toOffset: start)
        let tail = try readExactly(from: handle, count: Int(searchLength))

        for index in stride(from: tail.count - 22, through: 0, by: -1) {
            if readUInt32(tail, at: index) == endOfCentralDirectorySignature {
                return start + UInt64(index)
            }
        }

        throw ArchivePreviewError.invalidZip
    }

    private static func parseZip64Extra(_ extra: Data) -> (uncompressed: Int64?, compressed: Int64?)? {
        var offset = 0
        while offset + 4 <= extra.count {
            let headerID = readUInt16(extra, at: offset)
            let dataSize = Int(readUInt16(extra, at: offset + 2))
            let dataStart = offset + 4
            let dataEnd = dataStart + dataSize
            guard dataEnd <= extra.count else { break }

            if headerID == 0x0001 {
                var cursor = dataStart
                var uncompressed: Int64?
                var compressed: Int64?
                if cursor + 8 <= dataEnd {
                    uncompressed = Int64(bitPattern: readUInt64(extra, at: cursor))
                    cursor += 8
                }
                if cursor + 8 <= dataEnd {
                    compressed = Int64(bitPattern: readUInt64(extra, at: cursor))
                }
                return (uncompressed, compressed)
            }

            offset = dataEnd
        }
        return nil
    }

    private static func readExactly(from handle: FileHandle, count: Int) throws -> Data {
        guard count >= 0 else { throw ArchivePreviewError.invalidZip }
        if count == 0 { return Data() }

        var data = Data()
        data.reserveCapacity(count)

        while data.count < count {
            let chunk = try handle.read(upToCount: count - data.count)
            guard let chunk, !chunk.isEmpty else { break }
            data.append(chunk)
        }

        guard data.count == count else { throw ArchivePreviewError.invalidZip }
        return data
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func readUInt64(_ data: Data, at offset: Int) -> UInt64 {
        UInt64(readUInt32(data, at: offset))
            | (UInt64(readUInt32(data, at: offset + 4)) << 32)
    }
}

