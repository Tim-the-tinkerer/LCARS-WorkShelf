import Foundation

// MARK: - Cancellation

/// Thread-safe cancel flag for multi-item transfers running off the main actor.
public final class TransferCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

// MARK: - Progress

public struct TransferProgress: Equatable, Sendable {
    public enum Phase: String, Equatable, Sendable {
        case running
        case completed
        case cancelled
    }

    /// Items finished (success, skip, or fail).
    public let completed: Int
    public let total: Int
    /// Name of the item currently being processed (or last item when finished).
    public let currentName: String
    public let successCount: Int
    public let failureCount: Int
    public let skippedCount: Int
    public let phase: Phase

    public init(
        completed: Int,
        total: Int,
        currentName: String,
        successCount: Int,
        failureCount: Int,
        skippedCount: Int,
        phase: Phase
    ) {
        self.completed = completed
        self.total = total
        self.currentName = currentName
        self.successCount = successCount
        self.failureCount = failureCount
        self.skippedCount = skippedCount
        self.phase = phase
    }

    public var fractionComplete: Double {
        guard total > 0 else { return 0 }
        return min(1, Double(completed) / Double(total))
    }

    public var isActive: Bool { phase == .running }

    /// Status line such as `COPYING 3/10 — REPORT.PDF` or `MOVED 8/10 — CANCELLED`.
    public func statusLabel(verb: String) -> String {
        let name = currentName.isEmpty ? "…" : currentName.uppercased()
        switch phase {
        case .running:
            return "\(verb) \(completed)/\(total) — \(name)"
        case .cancelled:
            return "\(verb) \(successCount)/\(total) — CANCELLED"
        case .completed:
            if failureCount > 0 {
                return "\(verb) \(successCount)/\(total) — \(failureCount) FAILED"
            }
            return "\(verb) \(successCount)/\(total)"
        }
    }
}

// MARK: - Result

public enum TransferBatchKind: String, Equatable, Sendable {
    case copy
    case move
    case duplicate

    public var progressVerb: String {
        switch self {
        case .copy: return "COPYING"
        case .move: return "MOVING"
        case .duplicate: return "DUPLICATING"
        }
    }

    public var successVerb: String {
        switch self {
        case .copy: return "COPIED"
        case .move: return "MOVED"
        case .duplicate: return "DUPLICATED"
        }
    }
}

public struct TransferBatchResult: Equatable, Sendable {
    public let pairs: [FileOperations.TransferPair]
    public let failureCount: Int
    public let skippedCount: Int
    public let cancelled: Bool
    public let kind: TransferBatchKind

    public init(
        pairs: [FileOperations.TransferPair],
        failureCount: Int,
        skippedCount: Int,
        cancelled: Bool,
        kind: TransferBatchKind
    ) {
        self.pairs = pairs
        self.failureCount = failureCount
        self.skippedCount = skippedCount
        self.cancelled = cancelled
        self.kind = kind
    }

    public var successCount: Int { pairs.count }

    public var destinations: [URL] { pairs.map(\.destination) }
}

// MARK: - Coordinator

/// Multi-item transfer loop with progress callbacks and cooperative cancellation
/// between items (in-flight single-item `copyItem`/`moveItem` is not interruptible).
public enum TransferCoordinator {
    public static func paste(
        clipboard: FileClipboardState,
        into destinationDirectory: URL,
        conflictResolution: ConflictResolution? = nil,
        fileManager: FileManager = .default,
        cancellation: TransferCancellationToken? = nil,
        onProgress: ((TransferProgress) -> Void)? = nil
    ) -> TransferBatchResult {
        let kind: TransferBatchKind = clipboard.operation == .copy ? .copy : .move
        let sources = clipboard.urls

        guard FileOperations.canPaste(clipboard, into: destinationDirectory) else {
            report(
                onProgress,
                TransferProgress(
                    completed: 0,
                    total: sources.count,
                    currentName: "",
                    successCount: 0,
                    failureCount: sources.count,
                    skippedCount: 0,
                    phase: .completed
                )
            )
            return TransferBatchResult(
                pairs: [],
                failureCount: sources.count,
                skippedCount: 0,
                cancelled: false,
                kind: kind
            )
        }

        return runBatch(
            sources: sources,
            kind: kind,
            cancellation: cancellation,
            onProgress: onProgress
        ) { source in
            let single = FileClipboardState(urls: [source], operation: clipboard.operation)
            let pairs = try FileOperations.paste(
                clipboard: single,
                into: destinationDirectory,
                conflictResolution: conflictResolution,
                fileManager: fileManager
            )
            return pairs.first
        }
    }

    public static func move(
        sources: [URL],
        to destinationDirectory: URL,
        conflictResolution: ConflictResolution? = nil,
        fileManager: FileManager = .default,
        cancellation: TransferCancellationToken? = nil,
        onProgress: ((TransferProgress) -> Void)? = nil
    ) -> TransferBatchResult {
        runBatch(
            sources: sources,
            kind: .move,
            cancellation: cancellation,
            onProgress: onProgress
        ) { source in
            try FileOperations.move(
                source,
                to: destinationDirectory,
                conflictResolution: conflictResolution,
                fileManager: fileManager
            )
        }
    }

    public static func duplicate(
        sources: [URL],
        in directory: URL,
        conflictResolution: ConflictResolution? = nil,
        fileManager: FileManager = .default,
        cancellation: TransferCancellationToken? = nil,
        onProgress: ((TransferProgress) -> Void)? = nil
    ) -> TransferBatchResult {
        runBatch(
            sources: sources,
            kind: .duplicate,
            cancellation: cancellation,
            onProgress: onProgress
        ) { source in
            try FileOperations.duplicate(
                source,
                in: directory,
                conflictResolution: conflictResolution,
                fileManager: fileManager
            )
        }
    }

    // MARK: - Internals

    private static func runBatch(
        sources: [URL],
        kind: TransferBatchKind,
        cancellation: TransferCancellationToken?,
        onProgress: ((TransferProgress) -> Void)?,
        transferOne: (URL) throws -> FileOperations.TransferPair?
    ) -> TransferBatchResult {
        let total = sources.count
        var pairs: [FileOperations.TransferPair] = []
        var failures = 0
        var skipped = 0
        var lastName = ""

        if total == 0 {
            let empty = TransferProgress(
                completed: 0,
                total: 0,
                currentName: "",
                successCount: 0,
                failureCount: 0,
                skippedCount: 0,
                phase: .completed
            )
            report(onProgress, empty)
            return TransferBatchResult(
                pairs: [],
                failureCount: 0,
                skippedCount: 0,
                cancelled: false,
                kind: kind
            )
        }

        // One initial tick so the UI can show "0/N — first.file".
        if let first = sources.first {
            lastName = first.lastPathComponent
            report(
                onProgress,
                TransferProgress(
                    completed: 0,
                    total: total,
                    currentName: lastName,
                    successCount: 0,
                    failureCount: 0,
                    skippedCount: 0,
                    phase: .running
                )
            )
        }

        for (index, source) in sources.enumerated() {
            if cancellation?.isCancelled == true {
                let progress = TransferProgress(
                    completed: index,
                    total: total,
                    currentName: lastName,
                    successCount: pairs.count,
                    failureCount: failures,
                    skippedCount: skipped,
                    phase: .cancelled
                )
                report(onProgress, progress)
                return TransferBatchResult(
                    pairs: pairs,
                    failureCount: failures,
                    skippedCount: skipped,
                    cancelled: true,
                    kind: kind
                )
            }

            lastName = source.lastPathComponent

            do {
                if let pair = try transferOne(source) {
                    pairs.append(pair)
                } else {
                    skipped += 1
                }
            } catch {
                failures += 1
            }

            // Single progress pulse per completed item (not before+after).
            // UI layer may further throttle running-phase updates.
            report(
                onProgress,
                TransferProgress(
                    completed: index + 1,
                    total: total,
                    currentName: lastName,
                    successCount: pairs.count,
                    failureCount: failures,
                    skippedCount: skipped,
                    phase: .running
                )
            )
        }

        let finished = TransferProgress(
            completed: total,
            total: total,
            currentName: lastName,
            successCount: pairs.count,
            failureCount: failures,
            skippedCount: skipped,
            phase: .completed
        )
        report(onProgress, finished)

        return TransferBatchResult(
            pairs: pairs,
            failureCount: failures,
            skippedCount: skipped,
            cancelled: false,
            kind: kind
        )
    }

    private static func report(
        _ onProgress: ((TransferProgress) -> Void)?,
        _ progress: TransferProgress
    ) {
        onProgress?(progress)
    }
}
