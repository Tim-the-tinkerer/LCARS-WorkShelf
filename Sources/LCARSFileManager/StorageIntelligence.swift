import Foundation

struct TrashManifest: Equatable {
    let itemCount: Int
    let totalBytes: Int64
    let isAvailable: Bool
    let statusLabel: String

    static let unavailable = TrashManifest(
        itemCount: 0,
        totalBytes: 0,
        isAvailable: false,
        statusLabel: "FINDER AUTOMATION REQUIRED"
    )

    var reclaimableLabel: String {
        guard isAvailable else { return "RECLAIMABLE: —" }
        let size = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file).uppercased()
        return "RECLAIMABLE: \(size)"
    }

    var totalSizeLabel: String {
        guard isAvailable else { return "—" }
        return ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file).uppercased()
    }
}

struct SectorAnalysisSnapshot: Equatable {
    let folderName: String
    let entryCount: Int
    let hiddenCount: Int
    let largestFileName: String?
    let largestFileSize: Int64?
    let oldestFileName: String?
    let oldestModified: Date?

    static let empty = SectorAnalysisSnapshot(
        folderName: "—",
        entryCount: 0,
        hiddenCount: 0,
        largestFileName: nil,
        largestFileSize: nil,
        oldestFileName: nil,
        oldestModified: nil
    )

    var largestFileLabel: String {
        guard let largestFileName else { return "—" }
        if let largestFileSize {
            let size = ByteCountFormatter.string(fromByteCount: largestFileSize, countStyle: .file).uppercased()
            return "\(largestFileName.uppercased()) (\(size))"
        }
        return largestFileName.uppercased()
    }

    var oldestFileLabel: String {
        guard let oldestFileName, let oldestModified else { return "—" }
        let stamp = oldestModified.formatted(
            .dateTime.year().month(.twoDigits).day(.twoDigits)
        ).replacingOccurrences(of: "/", with: ".")
        return "\(oldestFileName.uppercased()) — \(stamp)"
    }
}

struct SectorScanReport: Equatable {
    let brokenSymlinks: [String]
    let permissionDenials: [String]
    let scannedEntryCount: Int

    static let empty = SectorScanReport(
        brokenSymlinks: [],
        permissionDenials: [],
        scannedEntryCount: 0
    )

    var statusLabel: String {
        if brokenSymlinks.isEmpty, permissionDenials.isEmpty {
            return "SECTOR CLEAR — NO ISSUES IN \(scannedEntryCount) ENTR(Y/IES)"
        }
        var parts: [String] = []
        if !brokenSymlinks.isEmpty {
            parts.append("\(brokenSymlinks.count) BROKEN SYMLINK(S)")
        }
        if !permissionDenials.isEmpty {
            parts.append("\(permissionDenials.count) PERMISSION DENIAL(S)")
        }
        return parts.joined(separator: " · ")
    }

    var isClear: Bool {
        brokenSymlinks.isEmpty && permissionDenials.isEmpty
    }
}

struct CapacityForecast: Equatable {
    let label: String

    static let insufficient = CapacityForecast(
        label: "AT CURRENT RATE — INSUFFICIENT HISTORY"
    )

    static let stable = CapacityForecast(
        label: "AT CURRENT RATE — SECTOR NOT FILLING"
    )

    static let unknownCapacity = CapacityForecast(
        label: "CAPACITY FORECAST UNAVAILABLE"
    )
}

enum TrashManifestLoader {
    static func load() async -> TrashManifest {
        let automation = TrashDirectoryLoader.automationStatus()
        guard automation.isAuthorized else {
            return TrashManifest(
                itemCount: 0,
                totalBytes: 0,
                isAvailable: false,
                statusLabel: automation.statusLabel
            )
        }

        return await Task.detached(priority: .utility) {
            let paths = TrashDirectoryLoader.paths()
            var totalBytes: Int64 = 0
            for path in paths {
                totalBytes += byteSize(of: path)
            }
            return TrashManifest(
                itemCount: paths.count,
                totalBytes: totalBytes,
                isAvailable: true,
                statusLabel: paths.isEmpty ? "TRASH EMPTY" : "ONLINE"
            )
        }.value
    }

    private static func byteSize(of url: URL) -> Int64 {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }

        if !isDirectory.boolValue {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return Int64(size)
        }

        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey]),
                  values.isDirectory != true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }
}

enum SectorAnalyzer {
    static func snapshot(for directory: URL) async -> SectorAnalysisSnapshot {
        await Task.detached(priority: .utility) {
            snapshotSync(for: directory)
        }.value
    }

    static func snapshot(from entries: [FileEntry], folderName: String) -> SectorAnalysisSnapshot {
        let hiddenCount = hiddenCount(in: entries)
        let files = entries.filter { !$0.isDirectory }
        let largest = files.max { ($0.size ?? 0) < ($1.size ?? 0) }
        let oldest = entries.min { $0.modified < $1.modified }

        return SectorAnalysisSnapshot(
            folderName: folderName.uppercased(),
            entryCount: entries.count,
            hiddenCount: hiddenCount,
            largestFileName: largest?.name,
            largestFileSize: largest?.size,
            oldestFileName: oldest?.name,
            oldestModified: oldest?.modified == .distantPast ? nil : oldest?.modified
        )
    }

    static func scan(for directory: URL) async -> SectorScanReport {
        await Task.detached(priority: .utility) {
            scanSync(for: directory)
        }.value
    }

    static func scan(entries: [FileEntry]) -> SectorScanReport {
        scanEntries(entries)
    }

    private static func snapshotSync(for directory: URL) -> SectorAnalysisSnapshot {
        let folderName = directory.lastPathComponent.isEmpty
            ? directory.path.uppercased()
            : directory.lastPathComponent.uppercased()

        guard let entries = listEntries(in: directory) else {
            return SectorAnalysisSnapshot(
                folderName: folderName,
                entryCount: 0,
                hiddenCount: 0,
                largestFileName: nil,
                largestFileSize: nil,
                oldestFileName: nil,
                oldestModified: nil
            )
        }

        let hiddenCount = hiddenCount(in: entries)
        let files = entries.filter { !$0.isDirectory }
        let largest = files.max { ($0.size ?? 0) < ($1.size ?? 0) }
        let oldest = entries.min { $0.modified < $1.modified }

        return SectorAnalysisSnapshot(
            folderName: folderName,
            entryCount: entries.count,
            hiddenCount: hiddenCount,
            largestFileName: largest?.name,
            largestFileSize: largest?.size,
            oldestFileName: oldest?.name,
            oldestModified: oldest?.modified == .distantPast ? nil : oldest?.modified
        )
    }

    private static func scanSync(for directory: URL) -> SectorScanReport {
        guard let entries = listEntries(in: directory) else {
            return .empty
        }
        return scanEntries(entries)
    }

    private static func scanEntries(_ entries: [FileEntry]) -> SectorScanReport {
        let fileManager = FileManager.default
        var brokenSymlinks: [String] = []
        var permissionDenials: [String] = []

        for entry in entries {
            let path = entry.url.path

            if !fileManager.isReadableFile(atPath: path) {
                permissionDenials.append(entry.name)
                continue
            }

            if let values = try? entry.url.resourceValues(forKeys: [.isSymbolicLinkKey]),
               values.isSymbolicLink == true {
                if let destination = try? fileManager.destinationOfSymbolicLink(atPath: path) {
                    let resolved: URL = if destination.hasPrefix("/") {
                        URL(fileURLWithPath: destination)
                    } else {
                        entry.url.deletingLastPathComponent().appendingPathComponent(destination)
                    }
                    if !fileManager.fileExists(atPath: resolved.standardizedFileURL.path) {
                        brokenSymlinks.append(entry.name)
                    }
                } else {
                    brokenSymlinks.append(entry.name)
                }
            }
        }

        return SectorScanReport(
            brokenSymlinks: brokenSymlinks,
            permissionDenials: permissionDenials,
            scannedEntryCount: entries.count
        )
    }

    static func hiddenCount(in entries: [FileEntry]) -> Int {
        // Prefer the already-known name-based flag; avoid main-actor metadata hits per row.
        entries.filter(\.isHidden).count
    }

    private static func listEntries(in directory: URL) -> [FileEntry]? {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return nil
        }

        guard let urls = try? fileManager.contentsOfDirectory(
            at: directory.standardizedFileURL,
            includingPropertiesForKeys: [
                .isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .isHiddenKey,
            ],
            options: []
        ) else {
            return nil
        }

        return urls.compactMap { url -> FileEntry? in
            guard let values = try? url.resourceValues(forKeys: [
                .isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .isHiddenKey,
            ]) else { return nil }

            return FileEntry(
                url: url,
                name: url.lastPathComponent,
                isDirectory: values.isDirectory ?? false,
                size: values.isDirectory == true ? nil : Int64(values.fileSize ?? 0),
                modified: values.contentModificationDate ?? .distantPast
            )
        }
    }
}

enum CapacityForecastCalculator {
    static let sampleInterval: TimeInterval = 1.5
    static let minimumConsumptionBytesPerSecond: Double = 1024

    static func forecast(from availableBytesSamples: [Int64]) -> CapacityForecast {
        guard availableBytesSamples.count >= 4,
              let latest = availableBytesSamples.last,
              latest > 0 else {
            return .insufficient
        }

        let window = availableBytesSamples
        let elapsed = Double(window.count - 1) * sampleInterval
        guard elapsed > 0 else { return .insufficient }

        let consumed = Double(window.first! - window.last!)
        let rate = consumed / elapsed
        guard rate > minimumConsumptionBytesPerSecond else { return .stable }

        let secondsRemaining = Double(latest) / rate
        let days = Int((secondsRemaining / 86_400).rounded())

        if days < 1 {
            let hours = max(1, Int((secondsRemaining / 3600).rounded()))
            return CapacityForecast(label: "AT CURRENT RATE, SECTOR FULL IN ~\(hours) HOUR(S)")
        }
        if days > 365 {
            let years = max(1, Int((Double(days) / 365).rounded()))
            return CapacityForecast(label: "AT CURRENT RATE, SECTOR FULL IN ~\(years) YEAR(S)")
        }
        return CapacityForecast(label: "AT CURRENT RATE, SECTOR FULL IN ~\(days) DAYS")
    }
}