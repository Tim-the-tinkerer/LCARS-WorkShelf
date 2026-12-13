import XCTest
@testable import LCARSFileManagerCore

final class NetworkMediaStagingCoordinatorTests: XCTestCase {
    func testConcurrentSessionsIsolateCancelFinalizeAndTelemetry() async throws {
        let workspace = try TempWorkspace()
        let payload = Data(repeating: 0x5A, count: 1_048_576)
        let sourceA = workspace.root.appendingPathComponent("movie-a.mkv")
        let sourceB = workspace.root.appendingPathComponent("movie-b.mkv")
        try payload.write(to: sourceA)
        try payload.write(to: sourceB)

        let idA = UUID()
        let idB = UUID()
        let partialA = workspace.root.appendingPathComponent(
            NetworkMediaStagingPolicy.partialCacheFileName(
                path: sourceA.path,
                pathExtension: "mkv",
                sessionID: idA
            )
        )
        let partialB = workspace.root.appendingPathComponent(
            NetworkMediaStagingPolicy.partialCacheFileName(
                path: sourceB.path,
                pathExtension: "mkv",
                sessionID: idB
            )
        )
        let finalA = workspace.root.appendingPathComponent("final-a.mkv")
        let finalB = workspace.root.appendingPathComponent("final-b.mkv")

        let coordinator = NetworkMediaStagingCoordinator()
        await coordinator.register(
            .init(id: idA, partialURL: partialA, finalURL: finalA, fileName: "movie-a.mkv")
        )
        await coordinator.register(
            .init(id: idB, partialURL: partialB, finalURL: finalB, fileName: "movie-b.mkv")
        )

        let canPurgeWhileLive = await coordinator.canPurge()
        let protected = await coordinator.protectedPartialPaths()
        XCTAssertFalse(canPurgeWhileLive)
        XCTAssertTrue(protected.contains(partialA.path))
        XCTAssertTrue(protected.contains(partialB.path))

        async let copyA: Void = coordinator.copyFile(
            from: sourceA,
            to: partialA,
            sessionID: idA,
            chunkSize: 1024
        )
        async let copyB: Void = coordinator.copyFile(
            from: sourceB,
            to: partialB,
            sessionID: idB,
            chunkSize: 1024
        )

        try await Task.sleep(nanoseconds: 15_000_000)

        let aCanDeleteB = await coordinator.canDeletePartial(partialB, sessionID: idA)
        let aDeletedB = await coordinator.deletePartialIfOwned(partialB, sessionID: idA)
        let aClearedB = await coordinator.clearDisplay(sessionID: idA)
        let aPublished = await coordinator.publishProgress(
            sessionID: idA,
            fraction: 0.99,
            megabytesPerSecond: 99
        )
        XCTAssertFalse(aCanDeleteB)
        XCTAssertFalse(aDeletedB)
        XCTAssertFalse(aClearedB)
        XCTAssertFalse(aPublished)

        let aPartial = await coordinator.cancel(sessionID: idA)
        XCTAssertEqual(aPartial?.path, partialA.path)
        if let aPartial {
            try? FileManager.default.removeItem(at: aPartial)
        }

        do {
            try await copyA
            // A may have finished the small copy before cancel; isolation still holds.
        } catch is CancellationError {
            // Expected when cancel lands mid-copy.
        } catch {
            XCTFail("Session A raised unexpected error: \(error)")
        }

        try await copyB

        let aCanFinalize = await coordinator.canFinalize(sessionID: idA)
        let aCompleted = await coordinator.complete(sessionID: idA)
        let aOwned = await coordinator.ownedPartial(sessionID: idA)
        let aClearedAfterCancel = await coordinator.clearDisplay(sessionID: idA)
        let aCanDeleteBAfterCancel = await coordinator.canDeletePartial(partialB, sessionID: idA)
        let aDeletedBAfterCancel = await coordinator.deletePartialIfOwned(partialB, sessionID: idA)
        XCTAssertFalse(aCanFinalize)
        XCTAssertNil(aCompleted)
        XCTAssertNil(aOwned)
        XCTAssertFalse(aClearedAfterCancel)
        XCTAssertFalse(aCanDeleteBAfterCancel)
        XCTAssertFalse(aDeletedBAfterCancel)
        XCTAssertTrue(FileManager.default.fileExists(atPath: partialB.path))

        let display = await coordinator.currentDisplay
        XCTAssertEqual(display.sessionID, idB)
        XCTAssertTrue(display.isActive)
        XCTAssertEqual(display.fileName, "movie-b.mkv")

        let bCanFinalize = await coordinator.canFinalize(sessionID: idB)
        let completedB = await coordinator.complete(sessionID: idB)
        let canPurgeAfterB = await coordinator.canPurge()
        let idle = await coordinator.currentDisplay
        XCTAssertTrue(bCanFinalize)
        XCTAssertEqual(completedB, finalB)
        XCTAssertTrue(canPurgeAfterB)
        XCTAssertFalse(idle.isActive)
        XCTAssertNil(idle.sessionID)
    }

    func testIdleIfNoLiveSessionsLeavesForeignDisplayIntact() async {
        let coordinator = NetworkMediaStagingCoordinator()
        let idA = UUID()
        let partial = URL(fileURLWithPath: "/tmp/a.partial-\(idA.uuidString.lowercased())")
        await coordinator.register(
            .init(
                id: idA,
                partialURL: partial,
                finalURL: URL(fileURLWithPath: "/tmp/a.mkv"),
                fileName: "live.mkv"
            )
        )

        let idledWhileLive = await coordinator.idleIfNoLiveSessions()
        let liveDisplay = await coordinator.currentDisplay
        XCTAssertFalse(idledWhileLive)
        XCTAssertTrue(liveDisplay.isActive)
        XCTAssertEqual(liveDisplay.sessionID, idA)

        _ = await coordinator.complete(sessionID: idA)
        let idledAfterComplete = await coordinator.idleIfNoLiveSessions()
        let idleDisplay = await coordinator.currentDisplay
        XCTAssertTrue(idledAfterComplete)
        XCTAssertFalse(idleDisplay.isActive)
        XCTAssertNil(idleDisplay.sessionID)
    }

    func testPurgeBlockedWhileSessionLive() async {
        let coordinator = NetworkMediaStagingCoordinator()
        let id = UUID()
        let partial = URL(fileURLWithPath: "/tmp/live.partial-\(id.uuidString.lowercased())")
        await coordinator.register(
            .init(
                id: id,
                partialURL: partial,
                finalURL: URL(fileURLWithPath: "/tmp/live.mkv"),
                fileName: "live.mkv"
            )
        )

        let canPurgeWhileLive = await coordinator.canPurge()
        let protected = await coordinator.protectedPartialPaths()
        let canDeleteOther = await coordinator.canDeletePartial(
            URL(fileURLWithPath: "/tmp/other"),
            sessionID: id
        )
        XCTAssertFalse(canPurgeWhileLive)
        XCTAssertEqual(protected, [partial.path])
        XCTAssertFalse(canDeleteOther)

        _ = await coordinator.cancel(sessionID: id)
        let canPurgeAfterCancel = await coordinator.canPurge()
        let protectedAfterCancel = await coordinator.protectedPartialPaths()
        XCTAssertTrue(canPurgeAfterCancel)
        XCTAssertTrue(protectedAfterCancel.isEmpty)
    }
}
