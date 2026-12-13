import XCTest
@testable import LCARSFileManagerCore

final class NetworkMediaStagingPolicyTests: XCTestCase {
    private let videoMKV = NetworkMediaKindFlags(
        isVideo: true,
        isAudio: false,
        isNativelyPlayableVideo: false,
        prefersWebKitAudio: false
    )
    private let videoMP4 = NetworkMediaKindFlags(
        isVideo: true,
        isAudio: false,
        isNativelyPlayableVideo: true,
        prefersWebKitAudio: false
    )
    private let audioOpus = NetworkMediaKindFlags(
        isVideo: false,
        isAudio: true,
        isNativelyPlayableVideo: false,
        prefersWebKitAudio: true
    )

    func testAutoStagesLargeMKVAndWebM() {
        let large: Int64 = 4 * 1024 * 1024 * 1024
        XCTAssertTrue(
            NetworkMediaStagingPolicy.shouldStage(
                isNetwork: true,
                pathExtension: "mkv",
                fileSize: large,
                mode: .auto,
                kind: videoMKV
            )
        )
        XCTAssertTrue(
            NetworkMediaStagingPolicy.shouldStage(
                isNetwork: true,
                pathExtension: "webm",
                fileSize: large,
                mode: .auto,
                kind: videoMKV
            )
        )
    }

    func testAutoStreamsLargeNativeMP4() {
        let large: Int64 = 4 * 1024 * 1024 * 1024
        XCTAssertFalse(
            NetworkMediaStagingPolicy.shouldStage(
                isNetwork: true,
                pathExtension: "mp4",
                fileSize: large,
                mode: .auto,
                kind: videoMP4
            )
        )
    }

    func testAutoStagesSmallNativeMP4() {
        let small: Int64 = 50 * 1024 * 1024
        XCTAssertTrue(
            NetworkMediaStagingPolicy.shouldStage(
                isNetwork: true,
                pathExtension: "mp4",
                fileSize: small,
                mode: .auto,
                kind: videoMP4
            )
        )
    }

    func testAlwaysStageOverridesContainerPolicy() {
        let large: Int64 = 4 * 1024 * 1024 * 1024
        XCTAssertTrue(
            NetworkMediaStagingPolicy.shouldStage(
                isNetwork: true,
                pathExtension: "mp4",
                fileSize: large,
                mode: .alwaysStage,
                kind: videoMP4
            )
        )
    }

    func testStreamDirectSuppressesStaging() {
        XCTAssertFalse(
            NetworkMediaStagingPolicy.shouldStage(
                isNetwork: true,
                pathExtension: "mkv",
                fileSize: 1024,
                mode: .streamDirectly,
                kind: videoMKV
            )
        )
    }

    func testLocalVolumeNeverStages() {
        XCTAssertFalse(
            NetworkMediaStagingPolicy.shouldStage(
                isNetwork: false,
                pathExtension: "mkv",
                fileSize: 1024,
                mode: .alwaysStage,
                kind: videoMKV
            )
        )
    }

    func testTimestampsMatchWithTolerance() {
        let a = Date(timeIntervalSince1970: 1_700_000_000)
        let b = a.addingTimeInterval(1.5)
        let c = a.addingTimeInterval(5)
        XCTAssertTrue(NetworkMediaStagingPolicy.timestampsMatch(a, b))
        XCTAssertFalse(NetworkMediaStagingPolicy.timestampsMatch(a, c))
        XCTAssertTrue(
            NetworkMediaStagingPolicy.isCacheIdentityValid(
                sourceSize: 100,
                sourceModified: a,
                destinationSize: 100,
                destinationModified: b
            )
        )
        XCTAssertFalse(
            NetworkMediaStagingPolicy.isCacheIdentityValid(
                sourceSize: 100,
                sourceModified: a,
                destinationSize: 99,
                destinationModified: b
            )
        )
    }

    func testPartialFileNamesAreSessionScoped() {
        let path = "/Volumes/Share/movie.mkv"
        let session = UUID(uuidString: "12345678-1234-1234-1234-1234567890ab")!
        let partial = NetworkMediaStagingPolicy.partialCacheFileName(
            path: path,
            pathExtension: "mkv",
            sessionID: session
        )
        let finalName = NetworkMediaStagingPolicy.finalCacheFileName(path: path, pathExtension: "mkv")
        XCTAssertTrue(NetworkMediaStagingPolicy.isPartialCacheFileName(partial))
        XCTAssertFalse(NetworkMediaStagingPolicy.isPartialCacheFileName(finalName))
        XCTAssertTrue(partial.contains(session.uuidString.lowercased()))
        XCTAssertNotEqual(partial, finalName)
    }

    func testEvictionSelectsOldestEntries() {
        let now = Date()
        let entries = [
            NetworkMediaStagingPolicy.CacheEntrySnapshot(
                path: "/cache/old",
                byteSize: 100,
                accessDate: now.addingTimeInterval(-1000)
            ),
            NetworkMediaStagingPolicy.CacheEntrySnapshot(
                path: "/cache/mid",
                byteSize: 100,
                accessDate: now.addingTimeInterval(-500)
            ),
            NetworkMediaStagingPolicy.CacheEntrySnapshot(
                path: "/cache/new",
                byteSize: 100,
                accessDate: now
            ),
        ]
        let remove = NetworkMediaStagingPolicy.entriesToEvict(
            entries: entries,
            totalBytes: 300,
            maxBytes: 250,
            additionalBytesNeeded: 100
        )
        XCTAssertFalse(remove.isEmpty)
        XCTAssertEqual(remove.first, "/cache/old")
        XCTAssertFalse(remove.contains("/cache/new") && remove.count == 1)
    }

    func testRequiredFreeBytesIncludesPipelineBudget() {
        let source: Int64 = 1_000_000_000
        let remux = NetworkMediaStagingPolicy.requiredFreeBytes(
            sourceSize: source,
            pathExtension: "mkv",
            needsTranscodeBudget: false
        )
        XCTAssertGreaterThan(remux, source + NetworkMediaStagingPolicy.freeSpaceMarginBytes)
        let transcode = NetworkMediaStagingPolicy.requiredFreeBytes(
            sourceSize: source,
            pathExtension: "webm",
            needsTranscodeBudget: true
        )
        XCTAssertGreaterThan(transcode, remux)
    }

    func testPreviewStatusLine() {
        let line = NetworkMediaStagingPolicy.previewStatusLine(
            fileName: "Film.mkv",
            progressFraction: 0.43,
            megabytesPerSecond: 18.6
        )
        XCTAssertTrue(line.contains("43%"))
        XCTAssertTrue(line.contains("18.6"))
        XCTAssertTrue(line.contains("FILM.MKV"))
    }

    func testAutoStagesWebKitAudio() {
        XCTAssertTrue(
            NetworkMediaStagingPolicy.shouldStage(
                isNetwork: true,
                pathExtension: "opus",
                fileSize: 80 * 1024 * 1024,
                mode: .auto,
                kind: audioOpus
            )
        )
    }
}
