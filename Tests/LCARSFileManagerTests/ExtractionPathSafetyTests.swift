import XCTest
@testable import LCARSFileManagerCore

final class ExtractionPathSafetyTests: XCTestCase {
    func testRejectsTraversalAndAbsoluteEntryNames() {
        XCTAssertFalse(ExtractionPathSafety.isSafeArchiveEntryName("../etc/passwd"))
        XCTAssertFalse(ExtractionPathSafety.isSafeArchiveEntryName("/etc/passwd"))
        XCTAssertFalse(ExtractionPathSafety.isSafeArchiveEntryName("\\windows\\system32"))
        XCTAssertFalse(ExtractionPathSafety.isSafeArchiveEntryName("C:\\secrets"))
        XCTAssertFalse(ExtractionPathSafety.isSafeArchiveEntryName("foo/../../bar"))
        XCTAssertFalse(ExtractionPathSafety.isSafeArchiveEntryName(""))
        XCTAssertFalse(ExtractionPathSafety.isSafeArchiveEntryName("a//b"))
    }

    func testAcceptsNormalRelativeEntryNames() {
        XCTAssertTrue(ExtractionPathSafety.isSafeArchiveEntryName("readme.txt"))
        XCTAssertTrue(ExtractionPathSafety.isSafeArchiveEntryName("docs/guide.md"))
        XCTAssertTrue(ExtractionPathSafety.isSafeArchiveEntryName("assets/img/logo.png"))
        XCTAssertTrue(ExtractionPathSafety.isSafeArchiveEntryName(".hidden"))
    }

    /// Real `zip -r` listings include directory entries ending with `/`.
    func testAcceptsDirectoryEntriesWithTrailingSlash() {
        XCTAssertTrue(ExtractionPathSafety.isSafeArchiveEntryName("folder/"))
        XCTAssertTrue(ExtractionPathSafety.isSafeArchiveEntryName("folder/file.txt"))
        XCTAssertTrue(ExtractionPathSafety.isSafeArchiveEntryName("a/b/c/"))
        // Still reject empty or multi-slash forms
        XCTAssertFalse(ExtractionPathSafety.isSafeArchiveEntryName("folder//"))
        XCTAssertFalse(ExtractionPathSafety.isSafeArchiveEntryName("folder//file"))
        XCTAssertFalse(ExtractionPathSafety.isSafeArchiveEntryName("../escape/"))
        XCTAssertFalse(ExtractionPathSafety.isSafeArchiveEntryName("/folder/file"))
    }

    func testZipStyleListingMatchesUnzipZ1() {
        // Simulated output of `unzip -Z1` for a normal nested archive.
        let listing = [
            "folder/",
            "folder/file.txt",
        ]
        for name in listing {
            XCTAssertTrue(
                ExtractionPathSafety.isSafeArchiveEntryName(name),
                "should accept ordinary ZIP entry: \(name)"
            )
        }
    }

    func testVerifyExtractedTreeAcceptsContainedFiles() throws {
        let workspace = try TempWorkspace()
        let root = try workspace.directory("extract")
        _ = try workspace.file("extract/ok.txt", contents: "safe")
        _ = try workspace.directory("extract/nested")
        _ = try workspace.file("extract/nested/deep.txt", contents: "also safe")

        XCTAssertNoThrow(try ExtractionPathSafety.verifyExtractedTree(root: root))
    }

    func testVerifyExtractedTreeRejectsOutboundSymlink() throws {
        let workspace = try TempWorkspace()
        let root = try workspace.directory("extract")
        let outside = try workspace.file("secret.txt", contents: "classified")
        let link = root.appendingPathComponent("escape")

        // Symlink pointing outside the extraction root
        try FileManager.default.createSymbolicLink(
            atPath: link.path,
            withDestinationPath: outside.path
        )

        XCTAssertThrowsError(try ExtractionPathSafety.verifyExtractedTree(root: root)) { error in
            guard case .outboundSymlink(let path) = error as? ExtractionPathSafety.Error else {
                XCTFail("expected outboundSymlink, got \(error)")
                return
            }
            // /var vs /private/var standardization can differ across APIs
            XCTAssertTrue(
                path.hasSuffix("/extract/escape") || path == link.path,
                "unexpected symlink path: \(path)"
            )
        }
    }

    func testIsContainedRequiresPrefixBoundary() {
        let root = URL(fileURLWithPath: "/tmp/extract", isDirectory: true)
        XCTAssertTrue(ExtractionPathSafety.isContained(
            URL(fileURLWithPath: "/tmp/extract/a.txt"),
            in: root
        ))
        XCTAssertTrue(ExtractionPathSafety.isContained(root, in: root))
        // Sibling path that shares a string prefix must not match
        XCTAssertFalse(ExtractionPathSafety.isContained(
            URL(fileURLWithPath: "/tmp/extract-evil/a.txt"),
            in: root
        ))
    }

    /// Package directories (`.app` / `.bundle`) must be inspected — outbound symlinks inside count.
    func testVerifyExtractedTreeRejectsOutboundSymlinkInsideAppPackage() throws {
        let workspace = try TempWorkspace()
        let root = try workspace.directory("extract")
        let package = try workspace.directory("extract/Payload.app")
        let contents = try workspace.directory("extract/Payload.app/Contents")
        let outside = try workspace.file("secret.txt", contents: "classified")
        let link = contents.appendingPathComponent("escape")

        try FileManager.default.createSymbolicLink(
            atPath: link.path,
            withDestinationPath: outside.path
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: package.path))

        XCTAssertThrowsError(try ExtractionPathSafety.verifyExtractedTree(root: root)) { error in
            guard case .outboundSymlink = error as? ExtractionPathSafety.Error else {
                XCTFail("expected outboundSymlink inside .app package, got \(error)")
                return
            }
        }
    }

    /// Unreadable subtrees must fail closed rather than silently skipping contents.
    func testVerifyExtractedTreeFailsClosedOnUnreadableSubtree() throws {
        let workspace = try TempWorkspace()
        let root = try workspace.directory("extract")
        let nested = try workspace.directory("extract/locked")
        _ = try workspace.file("extract/locked/hidden.txt", contents: "secret")

        // Deny all access so enumeration / resourceValues cannot inspect the subtree.
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o000],
            ofItemAtPath: nested.path
        )
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: nested.path
            )
        }

        // Some environments may still traverse; either escapedPath or enumerationFailed is fail-closed.
        XCTAssertThrowsError(try ExtractionPathSafety.verifyExtractedTree(root: root)) { error in
            guard let safety = error as? ExtractionPathSafety.Error else {
                XCTFail("expected ExtractionPathSafety.Error, got \(error)")
                return
            }
            switch safety {
            case .enumerationFailed, .escapedPath, .outboundSymlink:
                break
            case .unsafeEntry:
                XCTFail("unexpected unsafeEntry: \(safety)")
            }
        }
    }
}
