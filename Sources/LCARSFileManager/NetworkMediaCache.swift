import Foundation

struct NetworkMediaCacheStats: Equatable {
    let fileCount: Int
    let totalBytes: Int64

    static let empty = NetworkMediaCacheStats(fileCount: 0, totalBytes: 0)

    var sizeLabel: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file).uppercased()
    }
}

struct NetworkStagingTelemetry: Equatable {
    let isActive: Bool
    let fileName: String
    let liveMegabytesPerSecond: Double?
    let lastMegabytesPerSecond: Double?
    let progressFraction: Double?
    let sessionID: UUID?

    static let idle = NetworkStagingTelemetry(
        isActive: false,
        fileName: "",
        liveMegabytesPerSecond: nil,
        lastMegabytesPerSecond: nil,
        progressFraction: nil,
        sessionID: nil
    )

    var statusLabel: String {
        if isActive {
            return NetworkMediaStagingPolicy.previewStatusLine(
                fileName: fileName,
                progressFraction: progressFraction,
                megabytesPerSecond: liveMegabytesPerSecond
            )
        }
        if let lastMegabytesPerSecond {
            return String(format: "LAST STAGING — %.1f MB/S", lastMegabytesPerSecond)
        }
        return "STANDBY"
    }
}

/// Persists Core `NetworkMediaStagingMode` and cache budget preferences.
enum NetworkMediaStagingSettings {
    private static let modeKey = "lcars.networkMediaStagingMode"
    private static let maxCacheBytesKey = "lcars.networkMediaMaxCacheBytes"

    static func loadMode() -> NetworkMediaStagingMode {
        guard let raw = FileManagerPreferences.defaults.string(forKey: modeKey),
              let mode = NetworkMediaStagingMode(rawValue: raw) else {
            return .auto
        }
        return mode
    }

    static func saveMode(_ mode: NetworkMediaStagingMode) {
        FileManagerPreferences.defaults.set(mode.rawValue, forKey: modeKey)
    }

    static func loadMaxCacheBytes() -> Int64 {
        let stored = FileManagerPreferences.defaults.object(forKey: maxCacheBytesKey) as? NSNumber
        return stored?.int64Value ?? NetworkMediaStagingPolicy.defaultMaxCacheBytes
    }

    static func saveMaxCacheBytes(_ bytes: Int64) {
        FileManagerPreferences.defaults.set(bytes, forKey: maxCacheBytesKey)
    }
}

/// Copies media from network mounts into Caches for reliable playback.
/// Metadata + byte copy run off the main actor; UI receives session-scoped telemetry only.
@MainActor
enum NetworkMediaCache {
    private(set) static var stagingTelemetry = NetworkStagingTelemetry.idle
    /// True while any session is copying. Blocks PURGE CACHE from deleting live partials.
    private(set) static var isStagingActive = false
    private static let stagingCoordinator = NetworkMediaStagingCoordinator()

    static var canPurgeCache: Bool { !isStagingActive }

    // MARK: - Public API

    static func shouldStage(_ url: URL) -> Bool {
        // Not used on the playback hot path — `localURL` decides off the main actor.
        let isNetwork = NetworkVolume.isNetworkURL(url)
        let size = Int64(PreviewLoader.fileSize(at: url))
        return NetworkMediaStagingPolicy.shouldStage(
            isNetwork: isNetwork,
            pathExtension: url.pathExtension,
            fileSize: size,
            mode: NetworkMediaStagingSettings.loadMode(),
            kind: mediaKindFlags(for: url)
        )
    }

    static func cachedURLIfValid(for source: URL) -> URL? {
        guard NetworkVolume.isNetworkURL(source) else { return nil }
        let destination = finalCacheURL(for: source)
        return isCacheValid(source: source, destination: destination) ? destination : nil
    }

    /// Local-only cache probe — does not touch the network volume.
    nonisolated static func localCachedURLIfPresent(for source: URL) -> URL? {
        let destination = cacheRootDirectory().appendingPathComponent(
            NetworkMediaStagingPolicy.finalCacheFileName(
                path: source.standardizedFileURL.path,
                pathExtension: source.pathExtension
            )
        )
        guard FileManager.default.fileExists(atPath: destination.path) else { return nil }
        return destination
    }

    nonisolated static func isLocalCacheURL(_ url: URL) -> Bool {
        let root = cacheRootDirectory().standardizedFileURL.path
        let path = url.standardizedFileURL.path
        return path == root || path.hasPrefix(root + "/")
    }

    /// Stage if needed and return a local URL. On failure/cancel of a required stage, returns `nil`.
    /// When staging is not required, returns `source`.
    ///
    /// Decision-making (network metadata, size, cache identity) runs off the main actor.
    /// Telemetry is claimed only when a `.stage` plan starts — `.useSource` / `.useCached`
    /// do not steal or freeze another session's Engineering display.
    static func localURL(
        for source: URL,
        onStatus: @escaping @Sendable (String) -> Void
    ) async -> URL? {
        let sessionID = UUID()
        let mode = NetworkMediaStagingSettings.loadMode()
        let maxCache = NetworkMediaStagingSettings.loadMaxCacheBytes()
        let cacheRoot = cacheRootDirectory()

        // All network I/O / validation off the main actor.
        let plan = await Task.detached(priority: .userInitiated) { () -> StagePlan in
            Self.makeStagePlan(
                source: source,
                mode: mode,
                cacheRoot: cacheRoot,
                maxCacheBytes: maxCache,
                sessionID: sessionID
            )
        }.value

        switch plan {
        case .useSource:
            await idleTelemetryIfNoLiveSessions()
            return source
        case .useCached(let url):
            await idleTelemetryIfNoLiveSessions()
            return url
        case .insufficientSpace, .tooLarge:
            await idleTelemetryIfNoLiveSessions()
            onStatus(plan.statusMessage)
            return source
        case .stage(let work):
            await stagingCoordinator.register(
                NetworkMediaStagingCoordinator.LiveSession(
                    id: sessionID,
                    partialURL: work.partialURL,
                    finalURL: work.finalURL,
                    fileName: work.fileName
                )
            )
            await refreshTelemetryFromCoordinator()
            onStatus(NetworkMediaStagingPolicy.previewStatusLine(
                fileName: work.fileName,
                progressFraction: 0,
                megabytesPerSecond: nil
            ))

            let protected = await stagingCoordinator.protectedPartialPaths()
            for path in work.evictPaths where !protected.contains(path) {
                try? FileManager.default.removeItem(at: URL(fileURLWithPath: path))
            }

            do {
                let megabytesPerSecond = try await stagePartialFile(
                    work: work,
                    sessionID: sessionID,
                    onStatus: onStatus
                )

                guard await stagingCoordinator.canFinalize(sessionID: sessionID) else {
                    await abandonSession(sessionID, lastRate: stagingTelemetry.lastMegabytesPerSecond)
                    return nil
                }

                let finalized = await Task.detached(priority: .userInitiated) {
                    Self.finalizePartial(
                        source: work.source,
                        partial: work.partialURL,
                        final: work.finalURL,
                        sourceSize: work.sourceSize,
                        sourceModified: work.sourceModified
                    )
                }.value

                _ = await stagingCoordinator.complete(sessionID: sessionID)
                await refreshTelemetryFromCoordinator(lastMegabytesPerSecond: megabytesPerSecond)

                if let finalized {
                    return finalized
                }
                try? FileManager.default.removeItem(at: work.partialURL)
                return nil
            } catch {
                await abandonSession(sessionID, lastRate: stagingTelemetry.lastMegabytesPerSecond)
                return nil
            }
        }
    }

    static func cacheStatistics() -> NetworkMediaCacheStats {
        let root = cacheRootDirectory()
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return .empty
        }
        var totalBytes: Int64 = 0
        var fileCount = 0
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true else { continue }
            // Ignore abandoned partials in stats (still deletable via purge).
            if NetworkMediaStagingPolicy.isPartialCacheFileName(url.lastPathComponent) { continue }
            totalBytes += Int64(values.fileSize ?? 0)
            fileCount += 1
        }
        return NetworkMediaCacheStats(fileCount: fileCount, totalBytes: totalBytes)
    }

    @discardableResult
    static func purgeCache() -> NetworkMediaCacheStats {
        // Never wipe a live session's `.partial-<uuid>` mid-copy.
        guard canPurgeCache else { return cacheStatistics() }
        let root = cacheRootDirectory()
        let before = cacheStatistics()
        if let urls = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            for url in urls {
                try? FileManager.default.removeItem(at: url)
            }
        }
        if before.fileCount > 0 {
            stagingTelemetry = .idle
        }
        return before
    }

    // MARK: - Stage plan (off-main)

    private enum StagePlan: Sendable {
        case useSource
        case useCached(URL)
        case tooLarge
        case insufficientSpace
        case stage(StageWork)

        var statusMessage: String {
            switch self {
            case .tooLarge:
                return "NETWORK FILE TOO LARGE TO STAGE — STREAMING"
            case .insufficientSpace:
                return "INSUFFICIENT CACHE SPACE — STREAMING FROM NETWORK"
            default:
                return ""
            }
        }
    }

    private struct StageWork: Sendable {
        let source: URL
        let partialURL: URL
        let finalURL: URL
        let fileName: String
        let sourceSize: Int64
        let sourceModified: Date?
        let evictPaths: [String]
    }

    nonisolated private static func makeStagePlan(
        source: URL,
        mode: NetworkMediaStagingMode,
        cacheRoot: URL,
        maxCacheBytes: Int64,
        sessionID: UUID
    ) -> StagePlan {
        let isNetwork = isNetworkURL(source)
        let keys: Set<URLResourceKey> = [
            .fileSizeKey,
            .contentModificationDateKey,
            .isRegularFileKey,
        ]
        let values = try? source.resourceValues(forKeys: keys)
        let size = Int64(values?.fileSize ?? 0)
        let modified = values?.contentModificationDate
        let ext = source.pathExtension
        let kind = mediaKindFlagsOffMain(for: source)

        let should = NetworkMediaStagingPolicy.shouldStage(
            isNetwork: isNetwork,
            pathExtension: ext,
            fileSize: size,
            mode: mode,
            kind: kind
        )
        guard should else { return .useSource }

        try? FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)

        let finalName = NetworkMediaStagingPolicy.finalCacheFileName(
            path: source.standardizedFileURL.path,
            pathExtension: ext
        )
        let finalURL = cacheRoot.appendingPathComponent(finalName)
        if isCacheValidOffMain(
            sourceSize: size,
            sourceModified: modified,
            destination: finalURL
        ) {
            touchAccessDate(finalURL)
            return .useCached(finalURL)
        }

        if size > NetworkMediaStagingPolicy.hardStageBytes {
            return .tooLarge
        }

        let needsTranscode = NetworkMediaStagingPolicy.needsTranscodeBudget(pathExtension: ext)
        let required = NetworkMediaStagingPolicy.requiredFreeBytes(
            sourceSize: size,
            pathExtension: ext,
            needsTranscodeBudget: needsTranscode
        )

        let free = freeBytes(at: cacheRoot) ?? 0
        let snapshots = listCacheSnapshots(at: cacheRoot)
        let totalBytes = snapshots.reduce(Int64(0)) { $0 + $1.byteSize }
        let evict = NetworkMediaStagingPolicy.entriesToEvict(
            entries: snapshots,
            totalBytes: totalBytes,
            maxBytes: maxCacheBytes,
            additionalBytesNeeded: max(size, required - free)
        )

        // After planned eviction, re-check free space estimate.
        let freed = snapshots.filter { evict.contains($0.path) }.reduce(Int64(0)) { $0 + $1.byteSize }
        if free + freed < required {
            return .insufficientSpace
        }

        let partialName = NetworkMediaStagingPolicy.partialCacheFileName(
            path: source.standardizedFileURL.path,
            pathExtension: ext,
            sessionID: sessionID
        )
        let partialURL = cacheRoot.appendingPathComponent(partialName)

        return .stage(StageWork(
            source: source,
            partialURL: partialURL,
            finalURL: finalURL,
            fileName: source.lastPathComponent,
            sourceSize: size,
            sourceModified: modified,
            evictPaths: evict
        ))
    }

    // MARK: - Copy + finalize

    private static func stagePartialFile(
        work: StageWork,
        sessionID: UUID,
        onStatus: @escaping @Sendable (String) -> Void
    ) async throws -> Double {
        try await withThrowingTaskGroup(of: Double.self) { group in
            group.addTask {
                try Self.copyWithStagingProgress(
                    from: work.source,
                    to: work.partialURL,
                    fileName: work.fileName,
                    sourceSize: work.sourceSize,
                    sessionID: sessionID,
                    onStatus: onStatus
                )
            }
            guard let result = try await group.next() else {
                throw CancellationError()
            }
            return result
        }
    }

    nonisolated private static func copyWithStagingProgress(
        from source: URL,
        to destination: URL,
        fileName: String,
        sourceSize: Int64,
        sessionID: UUID,
        onStatus: @escaping @Sendable (String) -> Void
    ) throws -> Double {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: destination)
        fileManager.createFile(atPath: destination.path, contents: nil)

        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        let chunkSize = 1024 * 1024
        var copied: Int64 = 0
        let startedAt = Date()
        var lastPublish = Date.distantPast
        let publishInterval: TimeInterval = 0.12

        while true {
            try Task.checkCancellation()
            let chunk = input.readData(ofLength: chunkSize)
            if chunk.isEmpty { break }
            try output.write(contentsOf: chunk)
            copied += Int64(chunk.count)

            let now = Date()
            if now.timeIntervalSince(lastPublish) >= publishInterval {
                lastPublish = now
                let elapsed = max(now.timeIntervalSince(startedAt), 0.001)
                let megabytesPerSecond = Double(copied) / elapsed / 1_048_576
                let fraction: Double? = sourceSize > 0
                    ? min(1, Double(copied) / Double(sourceSize))
                    : nil
                let line = NetworkMediaStagingPolicy.previewStatusLine(
                    fileName: fileName,
                    progressFraction: fraction,
                    megabytesPerSecond: megabytesPerSecond
                )
                onStatus(line)
                let name = fileName
                Task { @MainActor in
                    await NetworkMediaCache.publishProgress(
                        sessionID: sessionID,
                        fileName: name,
                        fraction: fraction,
                        megabytesPerSecond: megabytesPerSecond
                    )
                }
            }
        }

        try Task.checkCancellation()
        let elapsed = max(Date().timeIntervalSince(startedAt), 0.001)
        let totalBytes = sourceSize > 0 ? sourceSize : copied
        return Double(totalBytes) / elapsed / 1_048_576
    }

    nonisolated private static func finalizePartial(
        source: URL,
        partial: URL,
        final: URL,
        sourceSize: Int64,
        sourceModified: Date?
    ) -> URL? {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: partial.path) else { return nil }

        // Apply source timestamps to the partial before publish.
        preserveModificationDate(sourceModified, on: partial)
        // Also try live source metadata (network may refine).
        preserveSourceModificationDate(from: source, to: partial)

        // Replace final atomically when possible.
        if fileManager.fileExists(atPath: final.path) {
            try? fileManager.removeItem(at: final)
        }
        do {
            try fileManager.moveItem(at: partial, to: final)
        } catch {
            try? fileManager.removeItem(at: partial)
            return nil
        }

        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let destValues = try? final.resourceValues(forKeys: keys)
        let srcValues = try? source.resourceValues(forKeys: keys)
        let ok = NetworkMediaStagingPolicy.isCacheIdentityValid(
            sourceSize: srcValues.flatMap { $0.fileSize.map(Int64.init) } ?? sourceSize,
            sourceModified: srcValues?.contentModificationDate ?? sourceModified,
            destinationSize: destValues.flatMap { $0.fileSize.map(Int64.init) },
            destinationModified: destValues?.contentModificationDate
        )
        if ok || fileExistsWithMatchingSize(source: source, destination: final) {
            touchAccessDate(final)
            return final
        }
        try? fileManager.removeItem(at: final)
        return nil
    }

    // MARK: - Telemetry

    private static func abandonSession(_ sessionID: UUID, lastRate: Double?) async {
        if let partial = await stagingCoordinator.cancel(sessionID: sessionID) {
            try? FileManager.default.removeItem(at: partial)
        }
        await refreshTelemetryFromCoordinator(lastMegabytesPerSecond: lastRate)
    }

    private static func idleTelemetryIfNoLiveSessions() async {
        _ = await stagingCoordinator.idleIfNoLiveSessions()
        await refreshTelemetryFromCoordinator()
    }

    private static func publishProgress(
        sessionID: UUID,
        fileName: String,
        fraction: Double?,
        megabytesPerSecond: Double?
    ) async {
        let published = await stagingCoordinator.publishProgress(
            sessionID: sessionID,
            fraction: fraction,
            megabytesPerSecond: megabytesPerSecond
        )
        guard published else { return }
        let last = stagingTelemetry.lastMegabytesPerSecond
        stagingTelemetry = NetworkStagingTelemetry(
            isActive: true,
            fileName: fileName,
            liveMegabytesPerSecond: megabytesPerSecond,
            lastMegabytesPerSecond: last,
            progressFraction: fraction,
            sessionID: sessionID
        )
    }

    private static func refreshTelemetryFromCoordinator(lastMegabytesPerSecond: Double? = nil) async {
        isStagingActive = await stagingCoordinator.isStaging
        let display = await stagingCoordinator.currentDisplay
        let last = lastMegabytesPerSecond ?? display.megabytesPerSecond ?? stagingTelemetry.lastMegabytesPerSecond
        stagingTelemetry = NetworkStagingTelemetry(
            isActive: display.isActive,
            fileName: display.fileName,
            liveMegabytesPerSecond: display.isActive ? display.megabytesPerSecond : nil,
            lastMegabytesPerSecond: last,
            progressFraction: display.progressFraction,
            sessionID: display.sessionID
        )
    }

    // MARK: - Helpers

    private static func mediaKindFlags(for url: URL) -> NetworkMediaKindFlags {
        NetworkMediaKindFlags(
            isVideo: PreviewLoader.isVideoFile(url),
            isAudio: PreviewLoader.isAudioFile(url),
            isNativelyPlayableVideo: PreviewLoader.isNativelyPlayableVideo(url),
            prefersWebKitAudio: PreviewLoader.prefersWebKitAudioPlayback(url)
        )
    }

    nonisolated private static func mediaKindFlagsOffMain(for url: URL) -> NetworkMediaKindFlags {
        // PreviewLoader is in the app target and is safe for file extension checks off-main.
        NetworkMediaKindFlags(
            isVideo: PreviewLoader.isVideoFile(url),
            isAudio: PreviewLoader.isAudioFile(url),
            isNativelyPlayableVideo: PreviewLoader.isNativelyPlayableVideo(url),
            prefersWebKitAudio: PreviewLoader.prefersWebKitAudioPlayback(url)
        )
    }

    nonisolated private static func isNetworkURL(_ url: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.volumeIsLocalKey, .isUbiquitousItemKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return false }
        if values.isUbiquitousItem == true { return true }
        return values.volumeIsLocal == false
    }

    nonisolated private static func cacheRootDirectory() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches
            .appendingPathComponent("com.lcars.filemanager", isDirectory: true)
            .appendingPathComponent("network-media", isDirectory: true)
    }

    private static func finalCacheURL(for source: URL) -> URL {
        cacheRootDirectory().appendingPathComponent(
            NetworkMediaStagingPolicy.finalCacheFileName(
                path: source.standardizedFileURL.path,
                pathExtension: source.pathExtension
            )
        )
    }

    private static func isCacheValid(source: URL, destination: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let sourceValues = try? source.resourceValues(forKeys: keys)
        let destinationValues = try? destination.resourceValues(forKeys: keys)
        return NetworkMediaStagingPolicy.isCacheIdentityValid(
            sourceSize: sourceValues.flatMap { $0.fileSize.map(Int64.init) },
            sourceModified: sourceValues?.contentModificationDate,
            destinationSize: destinationValues.flatMap { $0.fileSize.map(Int64.init) },
            destinationModified: destinationValues?.contentModificationDate
        )
    }

    nonisolated private static func isCacheValidOffMain(
        sourceSize: Int64,
        sourceModified: Date?,
        destination: URL
    ) -> Bool {
        guard FileManager.default.fileExists(atPath: destination.path) else { return false }
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let destinationValues = try? destination.resourceValues(forKeys: keys)
        return NetworkMediaStagingPolicy.isCacheIdentityValid(
            sourceSize: sourceSize,
            sourceModified: sourceModified,
            destinationSize: destinationValues.flatMap { $0.fileSize.map(Int64.init) },
            destinationModified: destinationValues?.contentModificationDate
        )
    }

    nonisolated private static func fileExistsWithMatchingSize(source: URL, destination: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: destination.path) else { return false }
        let keys: Set<URLResourceKey> = [.fileSizeKey]
        let s = try? source.resourceValues(forKeys: keys)
        let d = try? destination.resourceValues(forKeys: keys)
        return s?.fileSize == d?.fileSize
    }

    nonisolated private static func preserveSourceModificationDate(from source: URL, to destination: URL) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .creationDateKey]
        guard let values = try? source.resourceValues(forKeys: keys) else { return }
        preserveModificationDate(values.contentModificationDate, on: destination)
        if let created = values.creationDate {
            try? FileManager.default.setAttributes(
                [.creationDate: created],
                ofItemAtPath: destination.path
            )
        }
    }

    nonisolated private static func preserveModificationDate(_ date: Date?, on destination: URL) {
        guard let date else { return }
        try? FileManager.default.setAttributes(
            [.modificationDate: date],
            ofItemAtPath: destination.path
        )
    }

    nonisolated private static func touchAccessDate(_ url: URL) {
        // Do not rewrite modificationDate — that breaks size+mtime cache identity.
        var values = URLResourceValues()
        values.contentAccessDate = Date()
        var mutable = url
        try? mutable.setResourceValues(values)
    }

    nonisolated private static func freeBytes(at url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
        ])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            return important
        }
        if let available = values?.volumeAvailableCapacity {
            return Int64(available)
        }
        return nil
    }

    nonisolated private static func listCacheSnapshots(
        at root: URL
    ) -> [NetworkMediaStagingPolicy.CacheEntrySnapshot] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [
                .fileSizeKey,
                .contentAccessDateKey,
                .contentModificationDateKey,
                .isRegularFileKey,
            ],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls.compactMap { url -> NetworkMediaStagingPolicy.CacheEntrySnapshot? in
            guard let values = try? url.resourceValues(forKeys: [
                .fileSizeKey,
                .contentAccessDateKey,
                .contentModificationDateKey,
                .isRegularFileKey,
            ]),
            values.isRegularFile == true else { return nil }
            let access = values.contentAccessDate
                ?? values.contentModificationDate
                ?? .distantPast
            return NetworkMediaStagingPolicy.CacheEntrySnapshot(
                path: url.path,
                byteSize: Int64(values.fileSize ?? 0),
                accessDate: access
            )
        }
    }
}
