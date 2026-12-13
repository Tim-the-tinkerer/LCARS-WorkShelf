import XCTest
@testable import LCARSFileManagerCore

final class FileOperationsTests: XCTestCase {
    func testIsDescendantDetectsNestedPaths() {
        let parent = URL(fileURLWithPath: "/Users/test/Documents", isDirectory: true)
        let child = URL(fileURLWithPath: "/Users/test/Documents/project/file.txt")
        XCTAssertTrue(FileOperations.isDescendant(child, of: parent))
        XCTAssertTrue(FileOperations.isDescendant(parent, of: parent))
        XCTAssertFalse(FileOperations.isDescendant(parent, of: child))
    }

    func testCanPasteRejectsCutIntoSameParent() throws {
        let workspace = try TempWorkspace()
        let folder = try workspace.directory("folder")
        let file = try workspace.file("folder/note.txt")
        let clipboard = FileClipboardState(urls: [file], operation: .cut)
        XCTAssertFalse(FileOperations.canPaste(clipboard, into: folder))
    }

    func testCanPasteRejectsCutFolderIntoItself() throws {
        let workspace = try TempWorkspace()
        let folder = try workspace.directory("project")
        let clipboard = FileClipboardState(urls: [folder], operation: .cut)
        XCTAssertFalse(FileOperations.canPaste(clipboard, into: folder))
    }

    func testCanPasteRejectsCutFolderIntoDescendant() throws {
        let workspace = try TempWorkspace()
        let parent = try workspace.directory("parent")
        let child = try workspace.directory("parent/child")
        let clipboard = FileClipboardState(urls: [parent], operation: .cut)
        XCTAssertFalse(FileOperations.canPaste(clipboard, into: child))
    }

    func testCanPasteAllowsCopyIntoSameDirectory() throws {
        let workspace = try TempWorkspace()
        let folder = try workspace.directory("folder")
        let file = try workspace.file("folder/note.txt")
        let clipboard = FileClipboardState(urls: [file], operation: .copy)
        XCTAssertTrue(FileOperations.canPaste(clipboard, into: folder))
    }

    func testUniqueCopyDestinationAppendsCopySuffix() throws {
        let workspace = try TempWorkspace()
        let folder = try workspace.directory("folder")
        let source = try workspace.file("folder/report.txt", contents: "v1")
        let first = FileOperations.uniqueCopyDestination(for: source, in: folder)
        try "v2".write(to: first, atomically: true, encoding: .utf8)

        let second = FileOperations.uniqueCopyDestination(for: source, in: folder)
        XCTAssertEqual(second.lastPathComponent, "report copy 2.txt")
    }

    func testPasteCopyUsesKeepBothWhenDestinationExists() throws {
        let workspace = try TempWorkspace()
        let destination = try workspace.directory("dest")
        let source = try workspace.file("source.txt", contents: "source")
        try workspace.file("dest/source.txt", contents: "existing")

        let clipboard = FileClipboardState(urls: [source], operation: .copy)
        let results = try FileOperations.paste(
            clipboard: clipboard,
            into: destination,
            conflictResolution: .keepBoth
        )

        XCTAssertEqual(results.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: results[0].destination.path))
        XCTAssertTrue(results[0].destination.lastPathComponent.contains("copy"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testPasteCutReplaceOverwritesDestination() throws {
        let workspace = try TempWorkspace()
        let destination = try workspace.directory("dest")
        let source = try workspace.file("source.txt", contents: "new")
        try workspace.file("dest/source.txt", contents: "old")

        let clipboard = FileClipboardState(urls: [source], operation: .cut)
        let results = try FileOperations.paste(
            clipboard: clipboard,
            into: destination,
            conflictResolution: .replace
        )

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(try String(contentsOf: results[0].destination, encoding: .utf8), "new")
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertNotNil(results[0].replacedBackup)
        XCTAssertEqual(try String(contentsOf: results[0].replacedBackup!), "old")
    }

    func testReplaceKeepsOriginalWhenCopyFailsAfterStash() throws {
        let workspace = try TempWorkspace()
        let destination = try workspace.directory("dest")
        try workspace.file("dest/source.txt", contents: "old")
        // Point "source" at a path that cannot be copied as a file (missing).
        let missing = workspace.root.appendingPathComponent("missing-source.txt")

        let clipboard = FileClipboardState(urls: [missing], operation: .copy)
        XCTAssertThrowsError(
            try FileOperations.paste(
                clipboard: clipboard,
                into: destination,
                conflictResolution: .replace
            )
        )

        // Original destination content must still be present after failed replace.
        XCTAssertEqual(
            try String(contentsOf: destination.appendingPathComponent("source.txt")),
            "old"
        )
    }

    func testPasteCutSkipLeavesSourceInPlace() throws {
        let workspace = try TempWorkspace()
        let destination = try workspace.directory("dest")
        let source = try workspace.file("source.txt", contents: "new")
        try workspace.file("dest/source.txt", contents: "old")

        let clipboard = FileClipboardState(urls: [source], operation: .cut)
        let results = try FileOperations.paste(
            clipboard: clipboard,
            into: destination,
            conflictResolution: .skip
        )

        XCTAssertTrue(results.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(
            try String(contentsOf: destination.appendingPathComponent("source.txt")),
            "old"
        )
    }

    func testMoveRejectsInvalidDestination() throws {
        let workspace = try TempWorkspace()
        let folder = try workspace.directory("folder")
        let file = try workspace.file("folder/item.txt")

        XCTAssertThrowsError(try FileOperations.move(file, to: folder)) { error in
            XCTAssertEqual(error as? FileOperationError, .invalidDestination)
        }
    }

    func testConflictMessageFormatsSingleAndMultipleItems() {
        let destination = URL(fileURLWithPath: "/tmp/SECTOR", isDirectory: true)
        let one = [URL(fileURLWithPath: "/tmp/a.txt")]
        let many = [
            URL(fileURLWithPath: "/tmp/a.txt"),
            URL(fileURLWithPath: "/tmp/b.txt"),
        ]

        XCTAssertEqual(
            FileOperations.conflictMessage(for: one, in: destination, action: "PASTE"),
            "\"A.TXT\" ALREADY EXISTS IN SECTOR. CHOOSE HOW TO PASTE."
        )
        let multiple = FileOperations.conflictMessage(for: many, in: destination, action: "MOVE")
        XCTAssertTrue(multiple?.contains("2 ITEMS ALREADY EXIST IN SECTOR") == true)
    }

    func testConflictingSourcesDetectsExistingNames() throws {
        let workspace = try TempWorkspace()
        let destination = try workspace.directory("dest")
        let first = try workspace.file("a.txt")
        let second = try workspace.file("b.txt")
        try workspace.file("dest/a.txt")

        let clipboard = FileClipboardState(urls: [first, second], operation: .copy)
        let conflicts = FileOperations.conflictingSources(in: clipboard, destinationDirectory: destination)
        XCTAssertEqual(conflicts.map(\.lastPathComponent), ["a.txt"])
    }
}