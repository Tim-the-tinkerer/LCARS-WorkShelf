import XCTest
@testable import LCARSFileManagerCore

final class TransferUndoMappingTests: XCTestCase {
    func testAccumulateSuccessfulMovesSkipsFailedItemsWithoutMisaligningPairs() throws {
        let workspace = try TempWorkspace()
        let dest = try workspace.directory("dest")
        let a = try workspace.file("a.txt", contents: "A")
        let missing = workspace.root.appendingPathComponent("does-not-exist.txt")
        let b = try workspace.file("b.txt", contents: "B")

        let result = TransferUndoMapping.accumulateSuccessfulMoves(
            sources: [a, missing, b],
            destinationDirectory: dest,
            conflictResolution: nil
        )

        XCTAssertEqual(result.failureCount, 1)
        XCTAssertEqual(result.pairs.count, 2)
        XCTAssertEqual(result.pairs[0].source.lastPathComponent, "a.txt")
        XCTAssertEqual(result.pairs[0].destination.lastPathComponent, "a.txt")
        XCTAssertEqual(result.pairs[1].source.lastPathComponent, "b.txt")
        XCTAssertEqual(result.pairs[1].destination.lastPathComponent, "b.txt")

        let undoPairs = TransferUndoMapping.movedPairs(from: result.pairs)
        XCTAssertEqual(undoPairs.count, 2)
        XCTAssertEqual(undoPairs[0].from.lastPathComponent, "a.txt")
        XCTAssertEqual(undoPairs[0].to.lastPathComponent, "a.txt")
        XCTAssertEqual(undoPairs[1].from.lastPathComponent, "b.txt")
    }

    func testCreatedItemsPreserveReplacementBackup() throws {
        let workspace = try TempWorkspace()
        let dest = try workspace.directory("dest")
        let source = try workspace.file("note.txt", contents: "new")
        try workspace.file("dest/note.txt", contents: "old")

        let pairs = try FileOperations.paste(
            clipboard: FileClipboardState(urls: [source], operation: .copy),
            into: dest,
            conflictResolution: .replace
        )
        XCTAssertEqual(pairs.count, 1)
        XCTAssertNotNil(pairs[0].replacedBackup)

        let items = TransferUndoMapping.createdItems(from: pairs)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].url.lastPathComponent, "note.txt")
        XCTAssertEqual(items[0].replacedBackup, pairs[0].replacedBackup)
    }
}
