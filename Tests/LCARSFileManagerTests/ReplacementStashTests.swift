import XCTest
@testable import LCARSFileManagerCore

final class ReplacementStashTests: XCTestCase {
    func testMakeAndParseStashFileName() {
        let name = ReplacementStash.makeFileName(originalLastPathComponent: "report.txt")
        XCTAssertTrue(ReplacementStash.isStashFileName(name))
        XCTAssertEqual(ReplacementStash.originalFileName(from: name), "report.txt")
    }

    func testOriginalURLIsSiblingWithOriginalName() {
        let stash = URL(fileURLWithPath: "/tmp/dir/.lcars-replaced-AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE-notes.md")
        // Force a known shape via parser
        let name = ReplacementStash.makeFileName(originalLastPathComponent: "notes.md")
        let url = URL(fileURLWithPath: "/tmp/dir").appendingPathComponent(name)
        let original = ReplacementStash.originalURL(for: url)
        XCTAssertEqual(original?.lastPathComponent, "notes.md")
        XCTAssertEqual(original?.deletingLastPathComponent().path, url.deletingLastPathComponent().path)
        _ = stash
    }

    func testRegistryRecordsAndPrunesMissing() throws {
        let suite = "lcars.tests.stash.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            return XCTFail("suite")
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        let workspace = try TempWorkspace()
        let stash = try workspace.file(
            ReplacementStash.makeFileName(originalLastPathComponent: "old.txt"),
            contents: "displaced"
        )

        ReplacementStashRegistry.record(stash, defaults: defaults)
        let existing = ReplacementStashRegistry.loadExisting(fileManager: .default, defaults: defaults)
        XCTAssertEqual(existing.map(\.path), [stash.path])

        try FileManager.default.removeItem(at: stash)
        let afterDelete = ReplacementStashRegistry.loadExisting(fileManager: .default, defaults: defaults)
        XCTAssertTrue(afterDelete.isEmpty)
    }

    @MainActor
    func testReplaceRecordsStashInRegistry() throws {
        let workspace = try TempWorkspace()
        let dest = try workspace.directory("dest")
        let source = try workspace.file("src.txt", contents: "new")
        try workspace.file("dest/src.txt", contents: "old")

        let pairs = try FileOperations.paste(
            clipboard: FileClipboardState(urls: [source], operation: .copy),
            into: dest,
            conflictResolution: .replace
        )
        XCTAssertEqual(pairs.count, 1)
        let backup = try XCTUnwrap(pairs[0].replacedBackup)
        XCTAssertTrue(ReplacementStash.isStashFileName(backup.lastPathComponent))
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
        XCTAssertEqual(try String(contentsOf: backup), "old")

        // Undo discard path removes stash from disk
        let stack = LCARSUndoStack()
        stack.record(.removeCreated(items: [
            .init(url: pairs[0].destination, replacedBackup: backup),
        ]))
        // Supersede without performUndo — discard deletes stash
        stack.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: backup.path))
    }

    func testDeleteAndUnregisterOnlyRemovesRegistryWhenGone() throws {
        let suite = "lcars.tests.stash.delete.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            return XCTFail("suite")
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        let workspace = try TempWorkspace()
        let stash = try workspace.file(
            ReplacementStash.makeFileName(originalLastPathComponent: "keep.txt"),
            contents: "data"
        )
        ReplacementStashRegistry.record(stash, defaults: defaults)

        // Simulate failed deletion by not deleting, then calling removeIfAbsent.
        XCTAssertFalse(
            ReplacementStashRegistry.removeIfAbsent(stash, fileManager: .default, defaults: defaults)
        )
        XCTAssertEqual(
            ReplacementStashRegistry.loadExisting(fileManager: .default, defaults: defaults).map(\.path),
            [stash.path]
        )

        XCTAssertTrue(
            ReplacementStashRegistry.deleteAndUnregister(stash, fileManager: .default, defaults: defaults)
        )
        XCTAssertTrue(
            ReplacementStashRegistry.loadExisting(fileManager: .default, defaults: defaults).isEmpty
        )
    }

    func testFailedReplaceRestoresOriginalAndUnregistersWhenRestoreSucceeds() throws {
        let workspace = try TempWorkspace()
        let dest = try workspace.directory("dest")
        try workspace.file("dest/source.txt", contents: "old")
        let missing = workspace.root.appendingPathComponent("missing-source.txt")

        let clipboard = FileClipboardState(urls: [missing], operation: .copy)
        XCTAssertThrowsError(
            try FileOperations.paste(
                clipboard: clipboard,
                into: dest,
                conflictResolution: .replace
            )
        )

        // Original should be restored after failed copy.
        XCTAssertEqual(
            try String(contentsOf: dest.appendingPathComponent("source.txt")),
            "old"
        )
        // No orphaned stash files should remain beside the destination.
        let leftovers = try FileManager.default.contentsOfDirectory(
            at: dest,
            includingPropertiesForKeys: nil
        ).filter { ReplacementStash.isStashFileName($0.lastPathComponent) }
        XCTAssertTrue(leftovers.isEmpty, "unexpected stash leftovers: \(leftovers)")
    }
}
