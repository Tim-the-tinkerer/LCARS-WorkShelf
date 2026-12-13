import XCTest
@testable import LCARSFileManagerCore

final class LocalMediaPathSecurityTests: XCTestCase {
    private let token = "aabbccddeeff00112233445566778899"

    func testParseRequiresMatchingToken() {
        let ok = LocalMediaPathSecurity.parseTokenAndRelativePath(
            from: "/\(token)/movie.mp4",
            expectedToken: token
        )
        guard case .success(let parsed) = ok else {
            return XCTFail("expected success")
        }
        XCTAssertEqual(parsed.token, token)
        XCTAssertEqual(parsed.relative, "movie.mp4")

        let bad = LocalMediaPathSecurity.parseTokenAndRelativePath(
            from: "/wrong-token/movie.mp4",
            expectedToken: token
        )
        guard case .failure(.invalidToken) = bad else {
            return XCTFail("expected invalidToken")
        }
    }

    func testParseRejectsMissingRelativePath() {
        let result = LocalMediaPathSecurity.parseTokenAndRelativePath(
            from: "/\(token)",
            expectedToken: token
        )
        guard case .failure(.emptyRelativePath) = result else {
            return XCTFail("expected emptyRelativePath, got \(result)")
        }
    }

    func testResolveRejectsTraversalAndEscapes() throws {
        let workspace = try TempWorkspace()
        let root = try workspace.directory("media")
        _ = try workspace.file("media/safe.mp4", contents: "video")
        _ = try workspace.file("outside.mp4", contents: "secret")

        let traversal = LocalMediaPathSecurity.resolveFileURL(
            rootDirectory: root,
            relativePath: "../outside.mp4"
        )
        guard case .failure(.unsafeRelativePath) = traversal else {
            return XCTFail("expected unsafeRelativePath for ../, got \(traversal)")
        }

        let absoluteStyle = LocalMediaPathSecurity.resolveFileURL(
            rootDirectory: root,
            relativePath: "/etc/passwd"
        )
        // Leading empty component or absolute-looking segments rejected by name safety
        XCTAssertTrue(
            {
                if case .failure = absoluteStyle { return true }
                return false
            }()
        )
    }

    func testResolveAcceptsNestedSafeFile() throws {
        let workspace = try TempWorkspace()
        let root = try workspace.directory("hls")
        _ = try workspace.file("hls/stream/seg0.ts", contents: "ts")

        let result = LocalMediaPathSecurity.resolveFileURL(
            rootDirectory: root,
            relativePath: "stream/seg0.ts"
        )
        guard case .success(let file) = result else {
            return XCTFail("expected success, got \(result)")
        }
        XCTAssertTrue(file.url.path.hasSuffix("/stream/seg0.ts"))
        XCTAssertEqual(file.relativePath, "stream/seg0.ts")
    }

    func testResolveRejectsDirectory() throws {
        let workspace = try TempWorkspace()
        let root = try workspace.directory("media")
        _ = try workspace.directory("media/subdir")

        let result = LocalMediaPathSecurity.resolveFileURL(
            rootDirectory: root,
            relativePath: "subdir"
        )
        guard case .failure(.isDirectory) = result else {
            return XCTFail("expected isDirectory, got \(result)")
        }
    }

    func testResolveRejectsOutboundSymlink() throws {
        let workspace = try TempWorkspace()
        let root = try workspace.directory("media")
        let outside = try workspace.file("secret.mp4", contents: "nope")
        let link = root.appendingPathComponent("escape.mp4")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: outside.path)

        let result = LocalMediaPathSecurity.resolveFileURL(
            rootDirectory: root,
            relativePath: "escape.mp4"
        )
        guard case .failure(.escapedRoot) = result else {
            return XCTFail("expected escapedRoot, got \(result)")
        }
    }

    func testLoopbackOriginDetection() {
        XCTAssertTrue(LocalMediaPathSecurity.isLoopbackOrigin("http://127.0.0.1:9"))
        XCTAssertTrue(LocalMediaPathSecurity.isLoopbackOrigin("http://localhost:8080"))
        XCTAssertTrue(LocalMediaPathSecurity.isLoopbackOrigin("http://[::1]/80"))
        XCTAssertTrue(LocalMediaPathSecurity.isLoopbackOrigin("null"))
        XCTAssertFalse(LocalMediaPathSecurity.isLoopbackOrigin("https://evil.example"))
        // Prefix spoofing must not pass
        XCTAssertFalse(LocalMediaPathSecurity.isLoopbackOrigin("http://localhost.example.com"))
        XCTAssertFalse(LocalMediaPathSecurity.isLoopbackOrigin("http://127.0.0.1.evil.com"))
        XCTAssertFalse(LocalMediaPathSecurity.isLoopbackOrigin("http://notlocalhost"))
    }
}
