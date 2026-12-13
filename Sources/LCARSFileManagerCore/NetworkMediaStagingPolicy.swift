import Foundation

// MARK: - Mode

/// User preference for network-volume media staging before playback.
public enum NetworkMediaStagingMode: String, CaseIterable, Equatable, Sendable {
    /// Stage non-native containers (MKV/WebM/…); stream native MP4/MOV/M4V when large.
    case auto
    /// Stage all network media when space allows.
    case alwaysStage
    /// Never stage; stream / process from the network path.
    case streamDirectly

    public var label: String {
        switch self {
        case .auto: return "AUTO"
        case .alwaysStage: return "ALWAYS STAGE"
        case .streamDirectly: return "STREAM DIRECT"
        }
    }
}

// MARK: - Media kind flags (caller supplies; pure policy has no AppKit)

public struct NetworkMediaKindFlags: Equatable, Sendable {
    public let isVideo: Bool
    public let isAudio: Bool
    public let isNativelyPlayableVideo: Bool
    public let prefersWebKitAudio: Bool

    public init(
        isVideo: Bool,
        isAudio: Bool,
        isNativelyPlayableVideo: Bool,
        prefersWebKitAudio: Bool
    ) {
        self.isVideo = isVideo
        self.isAudio = isAudio
        self.isNativelyPlayableVideo = isNativelyPlayableVideo
        self.prefersWebKitAudio = prefersWebKitAudio
    }
}

// MARK: - Policy

/// Pure network-staging policy and cache-identity helpers (unit-tested in Core).
public enum NetworkMediaStagingPolicy {
    /// Soft cap: optional staging for streamable native containers.
    public static let softStageBytes: Int64 = 200 * 1024 * 1024
    /// Hard cap: refuse to stage larger files.
    public static let hardStageBytes: Int64 = 32 * 1024 * 1024 * 1024
    /// Keep substantial free space for OS + concurrent FFmpeg output.
    public static let freeSpaceMarginBytes: Int64 = 2 * 1024 * 1024 * 1024
    /// Default LRU budget for the network media cache.
    public static let defaultMaxCacheBytes: Int64 = 40 * 1024 * 1024 * 1024
    /// Timestamp equality tolerance (SMB vs APFS precision).
    public static let modificationDateTolerance: TimeInterval = 2.0

    public static let streamableNativeVideoExtensions: Set<String> = [
        "mp4", "m4v", "mov", "qt",
    ]

    public static let alwaysStageVideoExtensions: Set<String> = [
        "mkv", "webm", "avi", "wmv", "flv", "mpg", "mpeg", "mpe", "vob",
        "ogv", "3gp", "3g2", "mts", "m2ts", "ts", "divx", "asf", "rm",
        "rmvb", "f4v", "hevc", "h265", "mod", "tod", "mxf", "prores",
    ]

    public static let alwaysStageAudioExtensions: Set<String> = [
        "ogg", "oga", "opus", "weba", "wma",
    ]

    /// Whether a network media file should be staged locally under the given policy.
    public static func shouldStage(
        isNetwork: Bool,
        pathExtension: String,
        fileSize: Int64,
        mode: NetworkMediaStagingMode,
        kind: NetworkMediaKindFlags
    ) -> Bool {
        guard isNetwork else { return false }
        guard kind.isVideo || kind.isAudio else { return false }

        switch mode {
        case .streamDirectly:
            return false
        case .alwaysStage:
            return true
        case .auto:
            return shouldStageAutomatically(
                pathExtension: pathExtension.lowercased(),
                fileSize: fileSize,
                kind: kind
            )
        }
    }

    private static func shouldStageAutomatically(
        pathExtension ext: String,
        fileSize: Int64,
        kind: NetworkMediaKindFlags
    ) -> Bool {
        if streamableNativeVideoExtensions.contains(ext) {
            return fileSize > 0 && fileSize <= softStageBytes
        }
        if alwaysStageVideoExtensions.contains(ext) { return true }
        if kind.isVideo, !kind.isNativelyPlayableVideo { return true }
        if alwaysStageAudioExtensions.contains(ext) { return true }
        if kind.prefersWebKitAudio { return true }
        if fileSize > 0, fileSize <= softStageBytes { return true }
        return false
    }

    /// Free bytes required before starting a stage, including margin and likely FFmpeg output.
    public static func requiredFreeBytes(
        sourceSize: Int64,
        pathExtension: String,
        needsTranscodeBudget: Bool
    ) -> Int64 {
        let source = max(0, sourceSize)
        // FFmpeg remux/transcode can temporarily need ~1× output (remux) up to ~1.5× (transcode).
        let pipelineBudget: Int64 = needsTranscodeBudget
            ? Int64(Double(source) * 1.5)
            : (needsRemuxBudget(pathExtension: pathExtension) ? source : 0)
        return source + pipelineBudget + freeSpaceMarginBytes
    }

    public static func needsRemuxBudget(pathExtension: String) -> Bool {
        let ext = pathExtension.lowercased()
        return alwaysStageVideoExtensions.contains(ext) || ext == "mkv" || ext == "webm"
    }

    public static func needsTranscodeBudget(pathExtension: String) -> Bool {
        // Conservative: AV1 webm / unknown heavy containers may transcode fully.
        let ext = pathExtension.lowercased()
        return ext == "webm" || ext == "avi" || ext == "wmv" || ext == "flv"
    }

    /// Size + modification-date match with tolerance (not exact `Date` equality).
    public static func isCacheIdentityValid(
        sourceSize: Int64?,
        sourceModified: Date?,
        destinationSize: Int64?,
        destinationModified: Date?,
        tolerance: TimeInterval = modificationDateTolerance
    ) -> Bool {
        guard let sourceSize, let destinationSize, sourceSize == destinationSize else {
            return false
        }
        return timestampsMatch(sourceModified, destinationModified, tolerance: tolerance)
    }

    public static func timestampsMatch(
        _ a: Date?,
        _ b: Date?,
        tolerance: TimeInterval = modificationDateTolerance
    ) -> Bool {
        switch (a, b) {
        case (nil, nil):
            return true
        case let (a?, b?):
            return abs(a.timeIntervalSince(b)) <= tolerance
        default:
            return false
        }
    }

    // MARK: - Cache naming

    public static func stableHash(forPath path: String) -> String {
        var hash: UInt64 = 5381
        for byte in path.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return String(hash, radix: 16)
    }

    public static func finalCacheFileName(path: String, pathExtension: String) -> String {
        let key = stableHash(forPath: path)
        let ext = pathExtension.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        return "\(key)\(suffix)"
    }

    public static func partialCacheFileName(
        path: String,
        pathExtension: String,
        sessionID: UUID
    ) -> String {
        let key = stableHash(forPath: path)
        let ext = pathExtension.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        return "\(key).partial-\(sessionID.uuidString.lowercased())\(suffix)"
    }

    public static func isPartialCacheFileName(_ name: String) -> Bool {
        name.contains(".partial-")
    }

    // MARK: - LRU eviction selection (pure)

    public struct CacheEntrySnapshot: Equatable, Sendable {
        public let path: String
        public let byteSize: Int64
        public let accessDate: Date

        public init(path: String, byteSize: Int64, accessDate: Date) {
            self.path = path
            self.byteSize = byteSize
            self.accessDate = accessDate
        }
    }

    /// Paths to delete (oldest access first) so `totalBytes - removed + additionalNeeded ≤ maxBytes`
    /// and free-space pressure is relieved by `additionalNeeded`.
    public static func entriesToEvict(
        entries: [CacheEntrySnapshot],
        totalBytes: Int64,
        maxBytes: Int64,
        additionalBytesNeeded: Int64
    ) -> [String] {
        let targetCeiling = max(0, maxBytes - max(0, additionalBytesNeeded))
        let running = totalBytes
        guard running > targetCeiling || (additionalBytesNeeded > 0 && running + additionalBytesNeeded > maxBytes) else {
            return []
        }

        // Prefer final cache files; partials can also be reclaimed.
        let ordered = entries.sorted { $0.accessDate < $1.accessDate }
        var remove: [String] = []
        let needUnderMax = max(0, running + max(0, additionalBytesNeeded) - maxBytes)

        var freed: Int64 = 0
        for entry in ordered {
            if freed >= needUnderMax, running - freed <= targetCeiling {
                break
            }
            remove.append(entry.path)
            freed += max(0, entry.byteSize)
        }
        return remove
    }

    public static func previewStatusLine(
        fileName: String,
        progressFraction: Double?,
        megabytesPerSecond: Double?
    ) -> String {
        let name = fileName.uppercased()
        if let progressFraction, let megabytesPerSecond {
            return String(
                format: "STAGING %.0f%% — %.1f MB/S — %@",
                progressFraction * 100,
                megabytesPerSecond,
                name
            )
        }
        if let progressFraction {
            return String(format: "STAGING %.0f%% — %@", progressFraction * 100, name)
        }
        if let megabytesPerSecond {
            return String(format: "STAGING — %.1f MB/S — %@", megabytesPerSecond, name)
        }
        return "STAGING FROM NETWORK — \(name)"
    }
}
