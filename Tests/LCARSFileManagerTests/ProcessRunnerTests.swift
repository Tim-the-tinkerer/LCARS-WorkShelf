import XCTest
@testable import LCARSFileManagerCore

final class ProcessRunnerTests: XCTestCase {
    func testDrainsLargeBinaryOutputAndErrorsBeforeExit() {
        let finished = expectation(description: "Process exits after filling both pipes")
        DispatchQueue.global().async {
            defer { finished.fulfill() }
            do {
                let output = try ProcessRunner.run(
                    executable: "/bin/sh",
                    arguments: ["-c", """
                        dd if=/dev/zero bs=65536 count=4 2>/dev/null
                        dd if=/dev/zero bs=65536 count=5 1>&2 2>/dev/null
                        exit 17
                        """]
                )
                XCTAssertEqual(output.stdoutData, Data(repeating: 0, count: 4 * 65536))
                XCTAssertEqual(output.stderrData, Data(repeating: 0, count: 5 * 65536))
                XCTAssertEqual(output.exitCode, 17)
            } catch {
                XCTFail("Could not run process: \(error)")
            }
        }
        wait(for: [finished], timeout: 15)
    }

    func testPreservesArgumentsAndWorkingDirectory() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let literal = "File with spaces & $(literal)"
        let printed = try ProcessRunner.run(executable: "/usr/bin/printf", arguments: ["%s", literal])
        XCTAssertEqual(printed.stdout, literal)
        let pwd = try ProcessRunner.run(executable: "/bin/pwd", arguments: [], workingDirectory: directory)
        let path = pwd.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(URL(fileURLWithPath: path).resolvingSymlinksInPath(), directory.resolvingSymlinksInPath())
    }

    func testTextAndQuietCommands() async throws {
        let text = await ProcessRunner.nonemptyText(executable: "/usr/bin/printf", arguments: ["  value\n"])
        XCTAssertEqual(text, "value")
        let success = await ProcessRunner.succeeds(executable: "/bin/sh", arguments: ["-c", "exit 0"])
        let failure = await ProcessRunner.succeeds(executable: "/bin/sh", arguments: ["-c", "exit 9"])
        let missing = await ProcessRunner.succeeds(executable: "/nonexistent/workshelf-test-tool", arguments: [])
        XCTAssertTrue(success)
        XCTAssertFalse(failure)
        XCTAssertFalse(missing)
        XCTAssertNotNil(ExecutableLocator.locate("sh"))
    }
}
