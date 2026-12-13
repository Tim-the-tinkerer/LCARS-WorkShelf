import XCTest
@testable import LCARSFileManagerCore

final class TransferCoordinatorTests: XCTestCase {
    func testPasteReportsProgressPerItem() throws {
        let workspace = try TempWorkspace()
        let dest = try workspace.directory("dest")
        let a = try workspace.file("a.txt", contents: "A")
        let b = try workspace.file("b.txt", contents: "B")
        let c = try workspace.file("c.txt", contents: "C")

        var progressEvents: [TransferProgress] = []
        let result = TransferCoordinator.paste(
            clipboard: FileClipboardState(urls: [a, b, c], operation: .copy),
            into: dest,
            conflictResolution: nil,
            onProgress: { progressEvents.append($0) }
        )

        XCTAssertFalse(result.cancelled)
        XCTAssertEqual(result.pairs.count, 3)
        XCTAssertEqual(result.failureCount, 0)
        XCTAssertEqual(result.kind, .copy)

        // Initial 0/N tick + one pulse per completed item + final completed event.
        XCTAssertFalse(progressEvents.isEmpty)
        XCTAssertEqual(progressEvents.first?.completed, 0)
        XCTAssertEqual(progressEvents.last?.phase, .completed)
        XCTAssertEqual(progressEvents.last?.completed, 3)
        XCTAssertEqual(progressEvents.last?.successCount, 3)

        let fractions = progressEvents.map(\.fractionComplete)
        XCTAssertEqual(fractions.first, 0)
        XCTAssertEqual(fractions.last, 1)
    }

    func testCancelStopsBetweenItemsAndKeepsCompletedWork() throws {
        let workspace = try TempWorkspace()
        let dest = try workspace.directory("dest")
        let sources = try (0..<6).map { try workspace.file("item-\($0).txt", contents: "\($0)") }

        let token = TransferCancellationToken()
        var sawSecondItem = false

        let result = TransferCoordinator.paste(
            clipboard: FileClipboardState(urls: sources, operation: .copy),
            into: dest,
            conflictResolution: nil,
            cancellation: token,
            onProgress: { progress in
                // Cancel once the second item has started (completed == 1 after first finishes
                // or when currentName is the second file).
                if progress.completed >= 1, progress.phase == .running {
                    sawSecondItem = true
                    token.cancel()
                }
            }
        )

        XCTAssertTrue(sawSecondItem)
        XCTAssertTrue(result.cancelled)
        XCTAssertGreaterThanOrEqual(result.pairs.count, 1)
        XCTAssertLessThan(result.pairs.count, sources.count)

        // Completed files remain on disk; remaining sources were not all copied.
        let destContents = try FileManager.default.contentsOfDirectory(atPath: dest.path)
        XCTAssertEqual(destContents.count, result.pairs.count)
    }

    func testMoveBatchUsesCoordinatorKind() throws {
        let workspace = try TempWorkspace()
        let dest = try workspace.directory("dest")
        let a = try workspace.file("move-a.txt", contents: "A")
        let b = try workspace.file("move-b.txt", contents: "B")

        let result = TransferCoordinator.move(
            sources: [a, b],
            to: dest,
            conflictResolution: nil
        )

        XCTAssertEqual(result.kind, .move)
        XCTAssertEqual(result.pairs.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dest.appendingPathComponent("move-a.txt").path))
    }

    func testProgressStatusLabel() {
        let running = TransferProgress(
            completed: 2,
            total: 5,
            currentName: "Photo.jpg",
            successCount: 2,
            failureCount: 0,
            skippedCount: 0,
            phase: .running
        )
        XCTAssertEqual(running.statusLabel(verb: "COPYING"), "COPYING 2/5 — PHOTO.JPG")

        let cancelled = TransferProgress(
            completed: 2,
            total: 5,
            currentName: "Photo.jpg",
            successCount: 2,
            failureCount: 0,
            skippedCount: 0,
            phase: .cancelled
        )
        XCTAssertEqual(cancelled.statusLabel(verb: "MOVED"), "MOVED 2/5 — CANCELLED")
    }
}
