import Foundation

/// Maps successful file transfers to undo records without relying on parallel arrays.
public enum TransferUndoMapping {
    public static func movedPairs(
        from pairs: [FileOperations.TransferPair]
    ) -> [UndoAction.MovedPair] {
        pairs.map {
            UndoAction.MovedPair(
                from: $0.source.standardizedFileURL,
                to: $0.destination.standardizedFileURL,
                replacedBackup: $0.replacedBackup?.standardizedFileURL
            )
        }
    }

    public static func createdItems(
        from pairs: [FileOperations.TransferPair]
    ) -> [UndoAction.CreatedItem] {
        pairs.map {
            UndoAction.CreatedItem(
                url: $0.destination.standardizedFileURL,
                replacedBackup: $0.replacedBackup?.standardizedFileURL
            )
        }
    }

    /// Builds a move-undo stack by appending only successful transfers (partial multi-file safety).
    public static func accumulateSuccessfulMoves(
        sources: [URL],
        destinationDirectory: URL,
        conflictResolution: ConflictResolution?,
        fileManager: FileManager = .default,
        cancellation: TransferCancellationToken? = nil,
        onProgress: ((TransferProgress) -> Void)? = nil
    ) -> (pairs: [FileOperations.TransferPair], failureCount: Int) {
        let result = TransferCoordinator.move(
            sources: sources,
            to: destinationDirectory,
            conflictResolution: conflictResolution,
            fileManager: fileManager,
            cancellation: cancellation,
            onProgress: onProgress
        )
        return (result.pairs, result.failureCount)
    }
}
