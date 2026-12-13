import XCTest
@testable import LCARSFileManagerCore

@MainActor
final class TrashAndMoveTests: XCTestCase {
    func testCannotPasteIntoTrash() throws {
        let workspace = try TempWorkspace()
        let trash = workspace.trashURL()
        let destination = try workspace.directory("dest")
        let file = try workspace.file("note.txt")
        let clipboard = FileClipboardState(urls: [file], operation: .cut)

        XCTAssertFalse(FileDestinationRules.canPaste(
            clipboard: clipboard,
            into: trash,
            trashURL: trash
        ))
        XCTAssertTrue(FileDestinationRules.canPaste(
            clipboard: clipboard,
            into: destination,
            trashURL: trash
        ))
    }

    func testTrashMovesFileIntoTrashAndUndoRestores() throws {
        let workspace = try TempWorkspace()
        let file = try workspace.file("delete-me.txt", contents: "payload")
        let originalDirectory = file.deletingLastPathComponent()

        let trashedURL = try FileOperations.trash(file)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: trashedURL.path))

        let undoStack = LCARSUndoStack()
        undoStack.record(.restoreFromTrash(items: [
            .init(
                originalDirectory: originalDirectory,
                name: "delete-me.txt",
                trashedURL: trashedURL
            ),
        ]))

        let message = try undoStack.performUndo()
        XCTAssertTrue(message.contains("RESTORED"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: trashedURL.path))
        XCTAssertFalse(undoStack.canUndo)
    }

    func testTrashRestoreUsesKeepBothWhenOriginalNameExists() throws {
        let workspace = try TempWorkspace()
        let folder = try workspace.directory("restore-conflict")
        let replacement = try workspace.file("restore-conflict/delete-me.txt", contents: "replacement")
        let trashedSource = try workspace.file("trashed-original.txt", contents: "original")
        let trashedURL = try FileOperations.trash(trashedSource)

        let undoStack = LCARSUndoStack()
        undoStack.record(.restoreFromTrash(items: [
            .init(
                originalDirectory: folder,
                name: "delete-me.txt",
                trashedURL: trashedURL
            ),
        ]))

        _ = try undoStack.performUndo()

        let restoredFiles = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .map(\.lastPathComponent)
        XCTAssertTrue(restoredFiles.contains("delete-me.txt"))
        XCTAssertTrue(restoredFiles.contains(where: { $0.contains("copy") }))
        XCTAssertEqual(try String(contentsOf: replacement), "replacement")
    }

    func testMoveUndoReturnsFilesToOriginalLocation() throws {
        let workspace = try TempWorkspace()
        let destDir = try workspace.directory("dest")
        let file = try workspace.file("source/item.txt", contents: "move-me")

        guard let pair = try FileOperations.move(file, to: destDir) else {
            XCTFail("expected move to succeed")
            return
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: pair.destination.path))

        let undoStack = LCARSUndoStack()
        undoStack.record(.moveBack(pairs: [
            .init(from: file, to: pair.destination, replacedBackup: pair.replacedBackup),
        ]))
        let message = try undoStack.performUndo()

        XCTAssertTrue(message.contains("UNDID MOVE"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pair.destination.path))
    }

    func testMoveWithReplaceOverwritesDestinationFile() throws {
        let workspace = try TempWorkspace()
        let destDir = try workspace.directory("dest")
        let source = try workspace.file("source/shared.txt", contents: "new")
        try workspace.file("dest/shared.txt", contents: "old")

        guard let pair = try FileOperations.move(source, to: destDir, conflictResolution: .replace) else {
            XCTFail("expected move to succeed")
            return
        }

        XCTAssertEqual(try String(contentsOf: pair.destination), "new")
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertNotNil(pair.replacedBackup)
        XCTAssertEqual(try String(contentsOf: pair.replacedBackup!), "old")
    }

    func testMoveReplaceUndoRestoresDisplacedFile() throws {
        let workspace = try TempWorkspace()
        let destDir = try workspace.directory("dest")
        let source = try workspace.file("source/shared.txt", contents: "new")
        try workspace.file("dest/shared.txt", contents: "old")

        guard let pair = try FileOperations.move(source, to: destDir, conflictResolution: .replace) else {
            XCTFail("expected move to succeed")
            return
        }

        let undoStack = LCARSUndoStack()
        undoStack.record(.moveBack(pairs: [
            .init(from: source, to: pair.destination, replacedBackup: pair.replacedBackup),
        ]))
        _ = try undoStack.performUndo()

        XCTAssertEqual(try String(contentsOf: source), "new")
        XCTAssertEqual(
            try String(contentsOf: destDir.appendingPathComponent("shared.txt")),
            "old"
        )
    }

    func testPermanentDeleteRemovesFile() throws {
        let workspace = try TempWorkspace()
        let file = try workspace.file("erase.txt", contents: "gone")
        try FileOperations.permanentlyDelete(file)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testUndoCopyRemovesCreatedDuplicates() throws {
        let workspace = try TempWorkspace()
        let folder = try workspace.directory("folder")
        let source = try workspace.file("folder/original.txt", contents: "data")
        guard let pair = try FileOperations.duplicate(source, in: folder) else {
            XCTFail("expected duplicate to succeed")
            return
        }

        let undoStack = LCARSUndoStack()
        undoStack.record(.removeCreated(items: [.init(url: pair.destination)]))
        let message = try undoStack.performUndo()

        XCTAssertTrue(message.contains("REMOVED"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pair.destination.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testCopyReplaceUndoRestoresDisplacedFile() throws {
        let workspace = try TempWorkspace()
        let destination = try workspace.directory("dest")
        let source = try workspace.file("source.txt", contents: "new")
        try workspace.file("dest/source.txt", contents: "old")

        let clipboard = FileClipboardState(urls: [source], operation: .copy)
        let results = try FileOperations.paste(
            clipboard: clipboard,
            into: destination,
            conflictResolution: .replace
        )
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(try String(contentsOf: results[0].destination), "new")
        XCTAssertNotNil(results[0].replacedBackup)

        let undoStack = LCARSUndoStack()
        undoStack.record(.removeCreated(items: [
            .init(url: results[0].destination, replacedBackup: results[0].replacedBackup),
        ]))
        _ = try undoStack.performUndo()

        XCTAssertEqual(
            try String(contentsOf: destination.appendingPathComponent("source.txt")),
            "old"
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }
}